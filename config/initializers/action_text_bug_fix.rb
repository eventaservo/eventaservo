# frozen_string_literal: true

require "action_text/content"
require "action_text/attachables/remote_image"

module ActionText
  class Content
    # Renders attachments after sanitizing any inline `content` attribute on the node.
    #
    # @param options [Hash] Options forwarded to `attachment_for_node`
    # @yield [ActionText::Attachment] Each attachment to render
    # @return [ActionText::Content]
    def render_attachments(**options, &block)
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
