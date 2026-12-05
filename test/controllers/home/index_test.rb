# frozen_string_literal: true

require "test_helper"

# Covers format handling on the home index action.
class HomeController::IndexTest < ActionDispatch::IntegrationTest
  KALENDARO = {"Cookie" => "vidmaniero=kalendaro"}

  # Success cases
  test "returns success for HTML requests" do
    get "/", headers: KALENDARO.merge("Accept" => "text/html")

    assert_response :success
  end

  test "returns success for wildcard Accept headers" do
    get "/", headers: KALENDARO.merge("Accept" => "*/*")

    assert_response :success
  end

  test "returns success for Turbo requests accepting HTML fallback" do
    get "/", headers: KALENDARO.merge("Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml")

    assert_response :success
  end

  # Error cases
  test "returns not acceptable for JSON requests" do
    get "/", headers: KALENDARO.merge("Accept" => "application/json")

    assert_response :not_acceptable
  end

  test "returns not acceptable for ICS requests" do
    get "/", headers: KALENDARO.merge("Accept" => "text/calendar")

    assert_response :not_acceptable
  end

  test "returns not acceptable for plain text requests" do
    get "/", headers: KALENDARO.merge("Accept" => "text/plain")

    assert_response :not_acceptable
  end

  test "returns not acceptable for SVG requests" do
    get "/", headers: KALENDARO.merge("Accept" => "image/svg+xml")

    assert_response :not_acceptable
  end

  # Edge cases
  test "returns not acceptable for JSON requests without view mode cookie" do
    get "/", headers: {"Accept" => "application/json"}

    assert_response :not_acceptable
  end
end
