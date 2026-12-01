# frozen_string_literal: true

require "test_helper"

class Api::V3::OrganizationsController::IndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user)
    Users::RegenerateApiToken.call(user: @user)
    @headers = {"Authorization" => "Bearer #{@user.jwt_token}"}
  end

  test "returns paginated organizations ordered by name ascending" do
    get "/api/v3/organizations", params: {per_page: 2}, headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 2, json["organizations"].size
    names = json["organizations"].map { |org| org["name"] }
    assert_equal names.sort, names
    assert_equal 1, json["meta"]["page"]
    assert_equal 2, json["meta"]["per_page"]
    assert_equal Organization.count, json["meta"]["total_count"]
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\z/, json["organizations"].first["updated_at"])
  end

  test "filters organizations by country_code case-insensitively" do
    organizations(:ilei).update!(country: countries(:france))
    organizations(:sat).update!(country: countries(:france))
    organizations(:rotterdam_centre).update!(country: countries(:brazil))

    get "/api/v3/organizations", params: {country_code: "FR"}, headers: @headers

    assert_response :ok
    json = JSON.parse(response.body)
    short_names = json["organizations"].map { |org| org["short_name"] }
    assert_includes short_names, "ILEI"
    assert_includes short_names, "SAT"
    assert_not_includes short_names, "rotterdam_centre"
  end

  test "rejects query string user_token authentication" do
    get "/api/v3/organizations", params: {user_token: @user.jwt_token}

    assert_response :unauthorized
  end
end
