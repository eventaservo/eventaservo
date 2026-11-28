# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::UncancelTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:user)
    @other = users(:speaker)
    Users::RegenerateApiToken.call(user: @owner)
    Users::RegenerateApiToken.call(user: @other)
    @event = events(:valid_event)
    @event.update!(cancelled: true, cancel_reason: "Postponed")
  end

  test "allows event owner to uncancel event" do
    post "/api/v3/events/#{@event.uuid}/uncancel",
      headers: {"Authorization" => "Bearer #{@owner.jwt_token}"}

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal false, json["cancelled"]
    assert_nil json["cancel_reason"]
    assert_not @event.reload.cancelled?
    assert_nil @event.cancel_reason
  end

  test "forbids unauthorized user from uncancelling event" do
    post "/api/v3/events/#{@event.uuid}/uncancel",
      headers: {"Authorization" => "Bearer #{@other.jwt_token}"}

    assert_response :forbidden
    assert @event.reload.cancelled?
  end
end
