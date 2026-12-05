# frozen_string_literal: true

require "test_helper"

class EventPresenterTest < ActiveSupport::TestCase
  include Rails.application.routes.url_helpers

  test "#add_to_calendar_links has keys for the providers" do
    event = events(:valid_event)
    presenter = EventPresenter.new(event: event)
    links = presenter.add_to_calendar_links

    assert_includes links.keys, :ics
    assert_includes links.keys, :google
    assert_includes links.keys, :apple
    assert_includes links.keys, :outlook
    assert_includes links.keys, :yahoo
  end

  test "#add_to_calendar_links memoizes the generated links" do
    event = events(:valid_event)
    presenter = EventPresenter.new(event: event)

    first_call = presenter.add_to_calendar_links
    second_call = presenter.add_to_calendar_links

    assert_same first_call, second_call
  end
end
