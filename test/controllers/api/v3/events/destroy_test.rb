# frozen_string_literal: true

require "test_helper"

class Api::V3::EventsController::DestroyTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:user)
    @other = users(:speaker)
    Users::RegenerateApiToken.call(user: @owner)
    Users::RegenerateApiToken.call(user: @other)
    @event = events(:valid_event)
  end

  test "allows event owner to soft-delete event" do
    delete "/api/v3/events/#{@event.uuid}",
      headers: {"Authorization" => "Bearer #{@owner.jwt_token}"}

    assert_response :no_content
    assert Event.unscoped.find(@event.id).deleted?
  end

  test "forbids unauthorized user from deleting event" do
    delete "/api/v3/events/#{@event.uuid}",
      headers: {"Authorization" => "Bearer #{@other.jwt_token}"}

    assert_response :forbidden
    assert_not @event.reload.deleted?
  end
end
