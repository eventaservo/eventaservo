# frozen_string_literal: true

require "test_helper"

class Api::V1::EventsController::DeprecationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user)
    @headers = {
      "X-User-Email" => @user.email,
      "X-User-Token" => @user.authentication_token,
      "User-Agent" => "LegacyClient/1.0"
    }
  end

  test "sets Deprecation header and tracks Ahoy event for API v1 requests" do
    assert_difference -> { Ahoy::Event.where(name: "API Deprecated Version Used").count }, 1 do
      get "/api/v1/events.json",
        params: {komenca_dato: "2026-01-01", fina_dato: "2026-12-31"},
        headers: @headers
    end

    assert_response :ok
    assert_equal "true", response.headers["Deprecation"]

    tracked = Ahoy::Event.where(name: "API Deprecated Version Used").order(:id).last
    assert_equal "v1", tracked.properties["api_version"]
    assert_equal "/api/v1/events.json", tracked.properties["endpoint"]
    assert_equal "GET", tracked.properties["method"]
    assert_equal @user.id, tracked.properties["user_id"]
    assert_equal @user.username, tracked.properties["username"]
    assert_equal "LegacyClient/1.0", tracked.properties["user_agent"]
  end
end
