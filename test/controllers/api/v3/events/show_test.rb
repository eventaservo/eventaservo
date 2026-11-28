# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::ShowTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:speaker)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}"}
  end

  test "returns any non-deleted event by uuid" do
    event = events(:valid_event)

    get "/api/v3/events/#{event.uuid}", headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal event.uuid, json["uuid"]
    assert_equal event.title, json["title"]
  end

  test "returns 404 for unknown, invalid, or soft-deleted uuid" do
    get "/api/v3/events/not-a-uuid", headers: @headers
    assert_response :not_found
    assert_equal "Event not found", JSON.parse(response.body)["error"]

    get "/api/v3/events/#{SecureRandom.uuid}", headers: @headers
    assert_response :not_found
    assert_equal "Event not found", JSON.parse(response.body)["error"]

    deleted_event = events(:valid_event)
    deleted_event.update!(deleted: true)
    get "/api/v3/events/#{deleted_event.uuid}", headers: @headers
    assert_response :not_found
    assert_equal "Event not found", JSON.parse(response.body)["error"]
  end
end
