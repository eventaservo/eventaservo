# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::CreateTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}"}
  end

  test "creates an event owned by the authenticated user" do
    payload = {
      title: "API v3 Test Event",
      description: "Created through API v3",
      date_start: 2.months.from_now.iso8601,
      date_end: (2.months.from_now + 3.hours).iso8601,
      time_zone: "Etc/UTC",
      email: "v3@example.org",
      online: true
    }

    assert_difference "Event.count", 1 do
      post "/api/v3/events", params: payload, as: :json, headers: @headers
    end

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal "API v3 Test Event", json["title"]
    assert_equal @user.name, json["organizer"]
  end

  test "returns 422 when required fields are missing" do
    assert_no_difference "Event.count" do
      post "/api/v3/events", params: {title: ""}, as: :json, headers: @headers
    end

    assert_response :unprocessable_entity
    json = JSON.parse(response.body)
    assert_equal "Validation failed", json["error"]
    assert json["details"].present?
  end

  test "returns 422 with English details for invalid dates or missing contact" do
    payload = {
      title: "Invalid Dates Event",
      description: "End date before start date",
      date_start: (2.months.from_now + 3.hours).iso8601,
      date_end: 2.months.from_now.iso8601,
      time_zone: "Etc/UTC",
      online: true
    }

    assert_no_difference "Event.count" do
      post "/api/v3/events", params: payload, as: :json, headers: @headers
    end

    assert_response :unprocessable_entity
    json = JSON.parse(response.body)
    assert_equal "Validation failed", json["error"]
    assert_includes json["details"]["date_end"], "cannot be before the start date"
    assert_includes json["details"]["base"], "either site or email is required"
  end
end
