# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::UpdateTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:user)
    @other = users(:speaker)
    Users::RegenerateApiToken.call(user: @owner)
    Users::RegenerateApiToken.call(user: @other)
    @event = events(:valid_event)
  end

  test "allows event owner to update event" do
    patch "/api/v3/events/#{@event.uuid}",
      params: {title: "Updated via API v3"},
      as: :json,
      headers: {"Authorization" => "Bearer #{@owner.jwt_token}"}

    assert_response :ok
    assert_equal "Updated via API v3", JSON.parse(response.body)["title"]
    assert_equal "Updated via API v3", @event.reload.title
  end

  test "forbids unauthorized user from updating another user's event" do
    patch "/api/v3/events/#{@event.uuid}",
      params: {title: "Unauthorized Edit"},
      as: :json,
      headers: {"Authorization" => "Bearer #{@other.jwt_token}"}

    assert_response :forbidden
    assert_not_equal "Unauthorized Edit", @event.reload.title
  end
end
