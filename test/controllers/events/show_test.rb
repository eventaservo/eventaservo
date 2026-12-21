# frozen_string_literal: true

require "test_helper"

# Tests embedded attachment preloading and ICS responses for event pages.
class EventsController::ShowTest < ActionDispatch::IntegrationTest
  test "preloads embedded ActiveStorage blobs in rich text without N+1 queries" do
    event = events(:valid_event)
    blobs = 2.times.map do |i|
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("event-show-image-#{i}"),
        filename: "event_show_#{i}.png",
        content_type: "image/png"
      )
    end

    attachments = blobs.map do |blob|
      %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
    end
    event.update!(enhavo: "<p>Rich content</p>#{attachments.join}")

    blob_queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      blob_queries << payload[:sql] if payload[:sql].include?('"active_storage_blobs"')
    end

    begin
      get event_path(code: event.code)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_response :success
    assert_select "action-text-attachment", minimum: 2
    assert_operator blob_queries.size, :<=, 1,
      "Expected at most 1 active_storage_blobs query, got #{blob_queries.size}:\n#{blob_queries.join("\n")}"
  end

  test "still serves the webcal feed for an event" do
    event = events(:valid_event)

    get event_path(code: event.code, format: :ics)

    assert_response :success
    assert_match "BEGIN:VCALENDAR", response.body
  end
end
