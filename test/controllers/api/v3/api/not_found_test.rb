# frozen_string_literal: true

require "test_helper"

class Api::V3::ApiController::NotFoundTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}"}
  end

  test "returns 404 with English error and documentation link for unknown endpoints" do
    get "/api/v3/unknown_endpoint", headers: @headers

    assert_response :not_found
    json = JSON.parse(response.body)
    assert_equal "Endpoint not found", json["error"]
    assert_equal "https://api.eventaservo.org", json["documentation"]
  end
end
