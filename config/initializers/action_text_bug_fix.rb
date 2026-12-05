# frozen_string_literal: true

require "action_text/attachable"
require "action_text/content"
require "action_text/attachables/remote_image"

module ActionText
  # Batch-preloads ActionText attachable records (such as {ActiveStorage::Blob})
  # referenced by signed GlobalIDs across one or more rich text bodies so
  # rendering does not trigger N+1 queries through {GlobalID::Locator}.
  module AttachablePreloader
    CACHE_KEY = :action_text_preloaded_attachables

    module_function

    # Preloads all attachables referenced by +rich_texts+ for the duration of
    # the block, restoring any outer preloaded cache on exit.
    #
    # @param rich_texts [Array<ActionText::RichText, ActionText::Content, nil>]
    #   Rich text records or contents whose embedded SGIDs should be batch-loaded
    # @yield Executes with the thread-local attachable cache populated
    # @return [Object] The return value of the block
    def with_preloaded(rich_texts)
      previous_cache = Thread.current[CACHE_KEY]
      uncached_sgids = extract_sgids(rich_texts)
      uncached_sgids.reject! { |sgid| previous_cache.key?(sgid) } if previous_cache
      return yield if uncached_sgids.empty?

      loaded = load_attachables(uncached_sgids)
      Thread.current[CACHE_KEY] = previous_cache ? previous_cache.merge(loaded) : loaded
      yield
    ensure
      Thread.current[CACHE_KEY] = previous_cache
    end

    # Extracts unique non-blank attachment SGIDs from rich text records or contents.
    #
    # @param rich_texts [Array<ActionText::RichText, ActionText::Content, nil>]
    # @return [Array<String>]
    def extract_sgids(rich_texts)
      sgids = []

      Array(rich_texts).each do |rich_text|
        body = rich_text.respond_to?(:body) ? rich_text.body : rich_text
        next unless body.is_a?(ActionText::Content)

        body.fragment.find_all(ActionText::Attachment.tag_name).each do |node|
          sgid = node["sgid"]
          sgids << sgid if sgid.present?
        end
      end

      sgids.uniq
    end
    private_class_method :extract_sgids

    # Batch-locates records for the given attachable SGIDs using a single
    # {GlobalID::Locator.locate_many} call per model class.
    #
    # @param sgids [Array<String>] Unique attachment SGIDs
    # @return [Hash{String => Object, nil}] Map of SGID to located record or nil
    def load_attachables(sgids)
      cache = {}
      parsed = {}

      sgids.each do |sgid|
        gid = parse_sgid(sgid)
        if gid
          parsed[sgid] = gid
        else
          cache[sgid] = nil
        end
      end

      return cache if parsed.empty?

      unique_gids = parsed.values.uniq { |gid| record_key(gid.model_class, gid.model_id) }
      records_by_key = GlobalID::Locator
        .locate_many(unique_gids, ignore_missing: true)
        .each_with_object({}) { |record, map| map[record_key(record.class, record.id)] = record }

      parsed.each do |sgid, gid|
        record = records_by_key[record_key(gid.model_class, gid.model_id)]
        cache[sgid] = (record if record.is_a?(gid.model_class))
      end

      cache
    end
    private_class_method :load_attachables

    # Parses and verifies a signed GlobalID for the ActionText attachable purpose,
    # returning nil when the signature is invalid or the target class no longer exists.
    #
    # @param sgid [String]
    # @return [SignedGlobalID, nil]
    def parse_sgid(sgid)
      gid = SignedGlobalID.parse(sgid, for: ActionText::Attachable::LOCATOR_NAME)
      return nil unless gid

      gid.model_class
      gid
    rescue NameError
      nil
    end
    private_class_method :parse_sgid

    # Builds a stable lookup key for matching located records back to their GIDs,
    # normalizing ActiveRecord STI subclasses to their base class name.
    #
    # @param klass [Class]
    # @param id [Object]
    # @return [Array(String, String)]
    def record_key(klass, id)
      base_name = klass.respond_to?(:base_class) ? klass.base_class.name : klass.name
      [base_name, id.to_s]
    end
    private_class_method :record_key
  end

  # Serves attachable SGID lookups from {AttachablePreloader}'s thread-local
  # cache when populated, falling back to {ActionText::Attachable.from_attachable_sgid}.
  module PreloadedAttachableLookup
    # Resolves an attachable SGID from the preloaded cache when available.
    #
    # @param sgid [String, Array<String>] Signed GlobalID(s) to locate
    # @param options [Hash] Locator options forwarded to {GlobalID::Locator}
    # @return [ActionText::Attachable, Array<ActionText::Attachable>]
    # @raise [ActiveRecord::RecordNotFound] when the attachable is missing or disallowed
    def from_attachable_sgid(sgid, options = {})
      cache = Thread.current[AttachablePreloader::CACHE_KEY]
      if cache && !sgid.is_a?(Array) && cache.key?(sgid) && (options.keys - [:only]).empty?
        record = cache[sgid]
        if record && options[:only]
          allowed = Array(options[:only]).any? { |klass| record.is_a?(klass) }
          record = nil unless allowed
        end
        return record || raise(ActiveRecord::RecordNotFound)
      end

      super
    end
  end

  Attachable.singleton_class.prepend(PreloadedAttachableLookup)

  class Content
    # Renders attachments after sanitizing any inline `content` attribute on the node.
    # Batch-preloads embedded attachables when multiple attachments are present.
    #
    # @param options [Hash] Options forwarded to `attachment_for_node`
    # @yield [ActionText::Attachment] Each attachment to render
    # @return [ActionText::Content]
    def render_attachments(**options, &block)
      render_body = lambda do
        content = fragment.replace(ActionText::Attachment.tag_name) do |node|
          if node.key?("content") && node["content"].present?
            node["content"] = sanitize_content_attachment(node["content"])
          elsif node.key?("content")
            node.remove_attribute("content")
          end
          block.call(attachment_for_node(node, **options))
        end
        self.class.new(content, canonicalize: false)
      end

      if attachment_nodes.size > 1
        AttachablePreloader.with_preloaded([self], &render_body)
      else
        render_body.call
      end
    end
  end

  module Attachables
    # Guards RemoteImage against non-remote URLs (such as ephemeral browser `blob:`
    # URLs or relative paths) that cause Propshaft::MissingAssetError when rendered
    # through `image_tag`.
    module RemoteImageUrlGuard
      VALID_URL_REGEXP = %r{\A(?:https?://|/|data:image/)}i

      # Returns a RemoteImage only when the attachment URL is a valid HTTP(S),
      # protocol-relative, root-relative, or inline image data URL.
      #
      # @param node [Nokogiri::XML::Node] The attachment HTML node
      # @return [ActionText::Attachables::RemoteImage, nil]
      def from_node(node)
        return nil unless valid_remote_image_url?(node["url"])

        super
      end

      private

      # Checks whether a URL can be safely passed to `image_tag` without
      # triggering a Propshaft asset lookup.
      #
      # @param url [String, nil] The URL attribute from the attachment node
      # @return [Boolean]
      def valid_remote_image_url?(url)
        url.is_a?(String) && VALID_URL_REGEXP.match?(url)
      end
    end

    RemoteImage.singleton_class.prepend(RemoteImageUrlGuard)
  end
end
