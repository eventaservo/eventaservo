# frozen_string_literal: true

require "test_helper"

class Api::V2::ManagedEventsController::IndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}"}
  end

  test "returns paginated list of events manageable by authenticated user" do
    event = events(:valid_event)

    get "/api/v2/events", headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    assert_includes json["events"].map { |e| e["uuid"] }, event.uuid
    assert_equal 1, json["meta"]["page"]
    assert_equal 20, json["meta"]["per_page"]
    assert_operator json["meta"]["total_count"], :>=, 1
  end

  test "respects per_page parameter" do
    get "/api/v2/events", params: {per_page: 5}, headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 5, json["meta"]["per_page"]
  end

  test "returns 401 with English error key when token is missing" do
    get "/api/v2/events"

    assert_response :unauthorized
    json = JSON.parse(response.body)
    assert_equal "Missing authentication token", json["error"]
  end

  test "returns 403 when user account is disabled" do
    @user.update!(disabled: true)

    get "/api/v2/events", headers: @headers

    assert_response :forbidden
    json = JSON.parse(response.body)
    assert_equal "Account is disabled or unconfirmed", json["error"]
  end

  test "preloads embedded ActiveStorage blobs in rich text without N+1 queries" do
    blobs = 2.times.map do |i|
      ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("managed-image-#{i}"),
        filename: "managed_#{i}.png",
        content_type: "image/png"
      )
    end

    first_event = events(:valid_event)
    second_event = first_event.dup
    second_event.assign_attributes(
      title: "Second Managed Event",
      code: "mngv2",
      uuid: SecureRandom.uuid
    )
    second_event.save!

    [first_event, second_event].zip(blobs).each_with_index do |(event, blob), i|
      event.update!(
        enhavo: %(<p>Managed rich #{i}</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
      )
    end

    blob_queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      blob_queries << payload[:sql] if payload[:sql].include?('"active_storage_blobs"')
    end

    begin
      get "/api/v2/events", headers: @headers
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_response :ok
    assert_operator blob_queries.size, :<=, 1,
      "Expected at most 1 active_storage_blobs query, got #{blob_queries.size}:\n#{blob_queries.join("\n")}"

    json = JSON.parse(response.body)
    [first_event, second_event].each_with_index do |event, i|
      returned = json["events"].find { |item| item["uuid"] == event.uuid }
      assert_not_nil returned
      assert_includes returned["content"], "Managed rich #{i}"
      assert_includes returned["content"], "managed_#{i}.png"
    end
  end
end
