# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::CancelTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:user)
    @other = users(:speaker)
    Users::RegenerateApiToken.call(user: @owner)
    Users::RegenerateApiToken.call(user: @other)
    @event = events(:valid_event)
  end

  test "allows event owner to cancel event with reason" do
    post "/api/v3/events/#{@event.uuid}/cancel",
      params: {cancel_reason: "Weather"},
      as: :json,
      headers: {"Authorization" => "Bearer #{@owner.jwt_token}"}

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal true, json["cancelled"]
    assert_equal "Weather", json["cancel_reason"]
    assert @event.reload.cancelled?
    assert_equal "Weather", @event.cancel_reason
  end

  test "forbids unauthorized user from cancelling event" do
    post "/api/v3/events/#{@event.uuid}/cancel",
      headers: {"Authorization" => "Bearer #{@other.jwt_token}"}

    assert_response :forbidden
    assert_not @event.reload.cancelled?
  end
end
