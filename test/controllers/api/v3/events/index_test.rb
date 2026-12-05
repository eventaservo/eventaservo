# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::IndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:speaker)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}"}
  end

  test "lists all non-deleted events across users ordered by date_start ascending" do
    other_users_event = events(:valid_event)
    deleted_event = events(:valid_event).dup
    deleted_event.assign_attributes(
      title: "Deleted Event", code: "delv3", uuid: SecureRandom.uuid, deleted: true
    )
    deleted_event.save!

    get "/api/v3/events", headers: @headers

    assert_response :ok
    assert_nil response.headers["Deprecation"]

    json = JSON.parse(response.body)
    uuids = json["events"].map { |event| event["uuid"] }
    assert_includes uuids, other_users_event.uuid
    assert_not_includes uuids, deleted_event.uuid
    assert_equal 1, json["meta"]["page"]
    assert_equal 20, json["meta"]["per_page"]

    dates = json["events"].map { |event| Time.iso8601(event["date_start"]) }
    assert_equal dates.sort, dates
  end

  test "supports manageable, username, organization, country_code, and descending order filters" do
    own_event = events(:valid_event).dup
    own_event.assign_attributes(
      title: "Speaker Global Event", code: "spkv3", user: @user, uuid: SecureRandom.uuid
    )
    own_event.save!
    own_event.organizations << organizations(:ilei)

    get "/api/v3/events", params: {manageable: "true"}, headers: @headers
    assert_response :ok
    assert_equal [own_event.uuid], JSON.parse(response.body)["events"].map { |event| event["uuid"] }

    get "/api/v3/events", params: {username: "SPEAKER_USER"}, headers: @headers
    assert_response :ok
    assert_equal [own_event.uuid], JSON.parse(response.body)["events"].map { |event| event["uuid"] }

    get "/api/v3/events", params: {organization: "ilei"}, headers: @headers
    assert_response :ok
    assert_equal [own_event.uuid], JSON.parse(response.body)["events"].map { |event| event["uuid"] }

    get "/api/v3/events", params: {country_code: "AF"}, headers: @headers
    assert_response :ok
    af_uuids = JSON.parse(response.body)["events"].map { |event| event["uuid"] }
    assert_includes af_uuids, own_event.uuid
    assert_not_includes af_uuids, events(:past_event_danio_recent).uuid

    get "/api/v3/events", params: {order: "desc", per_page: 5}, headers: @headers
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 5, json["meta"]["per_page"]
    dates = json["events"].map { |event| Time.iso8601(event["date_start"]) }
    assert_operator dates.size, :>=, 2
    assert_equal dates.sort.reverse, dates
  end

  test "returns 200 with empty list when entity filter has no matches" do
    get "/api/v3/events", params: {organization: "nonexistent_org"}, headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal [], json["events"]
    assert_equal 0, json["meta"]["total_count"]
  end

  test "returns 422 with details for invalid structural filter parameters" do
    get "/api/v3/events",
      params: {month: "2026-05", date_from: "2026-05-01", order: "invalid"},
      headers: @headers

    assert_response :unprocessable_entity
    json = JSON.parse(response.body)
    assert_equal "Validation failed", json["error"]
    assert json["details"].key?("month")
    assert json["details"].key?("order")
  end

  test "rejects query string user_token authentication" do
    get "/api/v3/events", params: {user_token: @user.jwt_token}

    assert_response :unauthorized
    json = JSON.parse(response.body)
    assert_equal "Missing authentication token", json["error"]
  end

  test "returns 401 when token is missing or invalid" do
    get "/api/v3/events"
    assert_response :unauthorized
    assert_equal "Missing authentication token", JSON.parse(response.body)["error"]

    get "/api/v3/events", headers: {"Authorization" => "Bearer invalid.jwt.token"}
    assert_response :unauthorized
    assert_equal "Invalid authentication token", JSON.parse(response.body)["error"]
  end

  test "returns 403 when user account is disabled" do
    @user.update!(disabled: true)

    get "/api/v3/events", headers: @headers

    assert_response :forbidden
    assert_equal "Account is disabled or unconfirmed", JSON.parse(response.body)["error"]
  end

  test "renders events whose rich text contains a blob remote image attachment" do
    event = events(:valid_event)
    event.update!(
      enhavo: <<~HTML
        <p>Event details</p>
        <action-text-attachment url="blob:https://eventaservo.org/c70b824e-9268-430e-bb05-853b19b6294d" content-type="image/png"></action-text-attachment>
      HTML
    )

    get "/api/v3/events", headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    returned_event = json["events"].find { |item| item["uuid"] == event.uuid }
    assert_not_nil returned_event
    assert_includes returned_event["content"], "Event details"
  end

  test "preloads embedded ActiveStorage blobs in rich text without N+1 queries" do
    blobs = 3.times.map do |i|
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("image-data-#{i}"),
        filename: "poster_#{i}.png",
        content_type: "image/png"
      )
    end

    target_events = [events(:valid_event), events(:past_event_danio_recent), events(:past_event_danio_older)]
    target_events.zip(blobs).each_with_index do |(event, blob), i|
      event.update!(
        enhavo: %(<p>Rich event #{i}</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
      )
    end

    blob_queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      blob_queries << payload[:sql] if payload[:sql].include?('"active_storage_blobs"')
    end

    begin
      get "/api/v3/events", headers: @headers
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_response :ok
    assert_operator blob_queries.size, :<=, 1,
      "Expected at most 1 active_storage_blobs query, got #{blob_queries.size}:\n#{blob_queries.join("\n")}"

    json = JSON.parse(response.body)
    target_events.each_with_index do |event, i|
      returned = json["events"].find { |item| item["uuid"] == event.uuid }
      assert_not_nil returned
      assert_includes returned["content"], "Rich event #{i}"
      assert_includes returned["content"], "poster_#{i}.png"
    end
  end
end
