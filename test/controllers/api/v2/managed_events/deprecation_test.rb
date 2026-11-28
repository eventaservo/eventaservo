# frozen_string_literal: true

require "test_helper"

class Api::V2::ManagedEventsController::DeprecationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}", "User-Agent" => "LegacyClient/2.0"}
  end

  test "sets Deprecation header and tracks Ahoy event for API v2 requests" do
    assert_difference -> { Ahoy::Event.where(name: "API Deprecated Version Used").count }, 1 do
      get "/api/v2/events", headers: @headers
    end

    assert_response :ok
    assert_equal "true", response.headers["Deprecation"]

    tracked = Ahoy::Event.where(name: "API Deprecated Version Used").order(:id).last
    assert_equal "v2", tracked.properties["api_version"]
    assert_equal "/api/v2/events", tracked.properties["endpoint"]
    assert_equal "GET", tracked.properties["method"]
    assert_equal @user.id, tracked.properties["user_id"]
    assert_equal @user.username, tracked.properties["username"]
    assert_equal "LegacyClient/2.0", tracked.properties["user_agent"]
  end
end
