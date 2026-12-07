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

  test "creates an in-person event with country_code, organization_short_names, and tags in a flat JSON payload" do
    teacher = users(:teacher)
    Users::RegenerateApiToken.call(user: teacher)
    headers = {"Authorization" => "Bearer #{teacher.jwt_token}"}

    payload = {
      title: "Bordeaux Esperanto Meetup",
      description: "In-person event in Bordeaux",
      date_start: 2.months.from_now.iso8601,
      date_end: (2.months.from_now + 3.hours).iso8601,
      time_zone: "Europe/Paris",
      email: "bordeaux@example.org",
      online: false,
      city: "Bordeaux",
      country_code: "fr",
      organization_short_names: ["rotterdam_centre"],
      tags: ["Kurso", "Por junuloj"]
    }

    assert_difference "Event.count", 1 do
      post "/api/v3/events", params: payload, as: :json, headers: headers
    end

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal "Bordeaux", json.dig("location", "city")
    assert_equal "fr", json.dig("location", "country_code")
    assert_equal false, json["online"]
    assert_equal ["rotterdam_centre"], json["organizations"].map { |org| org["short_name"] }
    assert_includes json["tags"], "Kurso"
    assert_includes json["tags"], "Por junuloj"
  end

  test "creates an in-person event with uppercase country_code in a flat JSON payload" do
    payload = {
      title: "Paris Esperanto Meetup",
      description: "In-person event in Paris",
      date_start: 2.months.from_now.iso8601,
      date_end: (2.months.from_now + 3.hours).iso8601,
      time_zone: "Europe/Paris",
      email: "paris@example.org",
      online: false,
      city: "Paris",
      country_code: "FR"
    }

    assert_difference "Event.count", 1 do
      post "/api/v3/events", params: payload, as: :json, headers: @headers
    end

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal "fr", json.dig("location", "country_code")
  end

  test "creates an in-person event with nested event JSON payload" do
    payload = {
      event: {
        title: "Nested Payload Event",
        description: "Created with nested event key",
        date_start: 2.months.from_now.iso8601,
        date_end: (2.months.from_now + 3.hours).iso8601,
        time_zone: "Europe/Paris",
        email: "nested@example.org",
        online: false,
        city: "Lyon",
        country_code: "fr"
      }
    }

    assert_difference "Event.count", 1 do
      post "/api/v3/events", params: payload, as: :json, headers: @headers
    end

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal "Lyon", json.dig("location", "city")
    assert_equal "fr", json.dig("location", "country_code")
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
