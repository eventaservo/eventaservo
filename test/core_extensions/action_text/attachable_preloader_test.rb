# frozen_string_literal: true

require "test_helper"

class ActionText::AttachablePreloaderTest < ActiveSupport::TestCase
  test "batch-loads embedded blobs across multiple contents in a single query" do
    blobs = create_blobs(3)
    contents = blobs.map do |blob|
      ActionText::Content.new(%(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    end

    queries = capture_blob_queries do
      ActionText::AttachablePreloader.with_preloaded(contents) do
        contents.each_with_index do |content, i|
          assert_equal blobs[i], content.attachables.first
        end
      end
    end

    assert_equal 1, queries.size, "Expected 1 batch query, got #{queries.size}:\n#{queries.join("\n")}"
  end

  test "batch-loads multiple embedded blobs within a single content during rendering" do
    blobs = create_blobs(3)
    html = blobs.map { |blob| %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>) }.join
    content = ActionText::Content.new(html)

    queries = capture_blob_queries do
      rendered = content.to_s
      blobs.each { |blob| assert_includes rendered, blob.filename.to_s }
    end

    assert_equal 1, queries.size, "Expected 1 batch query, got #{queries.size}:\n#{queries.join("\n")}"
  end

  test "caches missing and invalid sgids without triggering fallback queries" do
    existing_blob = create_blobs(1).first
    deleted_blob = create_blobs(1).first
    deleted_sgid = deleted_blob.attachable_sgid
    deleted_blob.purge

    html = [
      %(<action-text-attachment sgid="#{existing_blob.attachable_sgid}"></action-text-attachment>),
      %(<action-text-attachment sgid="#{deleted_sgid}"></action-text-attachment>),
      %(<action-text-attachment sgid="invalid-sgid-token"></action-text-attachment>)
    ].join
    content = ActionText::Content.new(html)

    queries = capture_blob_queries do
      ActionText::AttachablePreloader.with_preloaded([content]) do
        attachables = content.attachables
        assert_equal existing_blob, attachables[0]
        assert_instance_of ActionText::Attachables::MissingAttachable, attachables[1]
        assert_instance_of ActionText::Attachables::MissingAttachable, attachables[2]
      end
    end

    assert_equal 1, queries.size, "Expected 1 batch query, got #{queries.size}:\n#{queries.join("\n")}"
  end

  test "respects the :only locator option when serving from cache" do
    blob = create_blobs(1).first
    content = ActionText::Content.new(%(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))

    ActionText::AttachablePreloader.with_preloaded([content]) do
      assert_equal blob, ActionText::Attachable.from_attachable_sgid(blob.attachable_sgid, only: ActiveStorage::Blob)
      assert_raises(ActiveRecord::RecordNotFound) do
        ActionText::Attachable.from_attachable_sgid(blob.attachable_sgid, only: User)
      end
    end
  end

  test "restores thread-local cache after nested calls and exceptions" do
    blobs = create_blobs(2)
    outer_content = ActionText::Content.new(%(<action-text-attachment sgid="#{blobs[0].attachable_sgid}"></action-text-attachment>))
    inner_content = ActionText::Content.new(%(<action-text-attachment sgid="#{blobs[1].attachable_sgid}"></action-text-attachment>))

    assert_nil Thread.current[ActionText::AttachablePreloader::CACHE_KEY]

    assert_raises(RuntimeError) do
      ActionText::AttachablePreloader.with_preloaded([outer_content]) do
        outer_cache = Thread.current[ActionText::AttachablePreloader::CACHE_KEY]
        assert outer_cache.key?(blobs[0].attachable_sgid)

        ActionText::AttachablePreloader.with_preloaded([inner_content]) do
          inner_cache = Thread.current[ActionText::AttachablePreloader::CACHE_KEY]
          assert inner_cache.key?(blobs[0].attachable_sgid)
          assert inner_cache.key?(blobs[1].attachable_sgid)
        end

        assert_equal outer_cache, Thread.current[ActionText::AttachablePreloader::CACHE_KEY]
        raise "boom"
      end
    end

    assert_nil Thread.current[ActionText::AttachablePreloader::CACHE_KEY]
  end

  private

  # Creates temporary ActiveStorage::Blob records for attachment tests.
  #
  # @param count [Integer]
  # @return [Array<ActiveStorage::Blob>]
  def create_blobs(count)
    count.times.map do |i|
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("blob-data-#{i}-#{SecureRandom.hex(4)}"),
        filename: "file_#{i}.png",
        content_type: "image/png"
      )
    end
  end

  # Captures SQL queries touching the active_storage_blobs table during the block.
  #
  # @yield
  # @return [Array<String>]
  def capture_blob_queries
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      queries << payload[:sql] if payload[:sql].include?('"active_storage_blobs"')
    end

    yield
    queries
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end
end
