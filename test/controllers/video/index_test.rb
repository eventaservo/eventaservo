# frozen_string_literal: true

require "test_helper"

class VideoController::IndexTest < ActionDispatch::IntegrationTest
  test "should get index" do
    video = videos(:rails_conference_video)
    get video_url
    assert_response :success
    assert_match video.title, response.body
  end

  test "eager loads attachments, events, and organizations without N+1 queries" do
    Video.find_each do |video|
      video.bildo.attach(io: file_fixture("jes.png").open, filename: "jes.png", content_type: "image/png")
      video.evento.organizations << organizations(:rotterdam_centre)
    end

    patterns = {
      attachments: /FROM "active_storage_attachments" WHERE "active_storage_attachments"\."record_id" =/,
      blobs: /FROM "active_storage_blobs" WHERE "active_storage_blobs"\."id" =/,
      events: /FROM "events" WHERE "events"\."deleted" = .* AND "events"\."id" =/,
      organizations: /FROM "organizations" INNER JOIN "organization_events"/
    }
    queries = Hash.new { |hash, key| hash[key] = [] }

    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      patterns.each do |name, pattern|
        queries[name] << payload[:sql] if payload[:sql].match?(pattern)
      end
    end

    begin
      get video_url
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_response :success
    assert_operator videos.count, :>=, 2

    patterns.each do |name, pattern|
      assert_operator queries[name].size, :<=, 1,
        "Expected at most 1 #{name} query, got #{queries[name].size}:\n#{queries[name].join("\n")}"
    end
  end
end
