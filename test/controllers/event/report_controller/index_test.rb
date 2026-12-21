# frozen_string_literal: true

require "test_helper"

class Event::ReportController::IndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = create(:user)
    sign_in @user
  end

  test "index eager loads report authors" do
    create_list(:event, 3).each do |event|
      create(:event_report, event:, user: create(:user))
    end

    ActiveRecord::Base.connection.clear_query_cache

    assert_queries_match(/FROM "event_reports"/i, count: 1) do
      assert_queries_match(/FROM "users"/i, count: 1) do
        get reports_path
      end
    end

    assert_response :success
  end

  test "index preloads countries and organizations for each reported event" do
    events = [events(:valid_event), events(:esperanto_meetup), events(:past_event_danio_recent)]
    organizations = [organizations(:rotterdam_centre), organizations(:sao_paulo_klubo), organizations(:tokyo_society)]

    events.zip(organizations).each do |event, organization|
      OrganizationEvent.create!(event:, organization:)
      Event::Report.create!(event:, user: users(:user), title: "Report", url: "https://example.org/reports/#{event.code}")
    end

    assert_equal 3, Event.with_reports.count

    ActiveRecord::Base.connection.clear_query_cache

    assert_queries_match(/FROM "countries"/i, count: 1) do
      assert_queries_match(/FROM "organization_events"/i, count: 1) do
        assert_queries_match(/FROM "organizations"/i, count: 1) do
          get reports_path
        end
      end
    end

    assert_response :success
    assert_select "[data-report-event-row]", 3
  end
end
