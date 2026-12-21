# frozen_string_literal: true

require "test_helper"

class OrganizationsController::ShowTest < ActionDispatch::IntegrationTest
  test "should get show" do
    organization = create(:organization)
    get organization_url(short_name: organization.short_name)
    assert_response :success
  end

  test "should render phone link when organization has phone" do
    organization = create(:organization, phone: "+55 11 99999-9999")
    get organization_url(short_name: organization.short_name)
    assert_response :success
    assert_select "a[href='tel:+55 11 99999-9999']", text: "+55 11 99999-9999"
  end

  test "eager loads organizations for event lists" do
    organization = organizations(:rotterdam_centre)
    3.times do |i|
      event = create(:event, date_start: (i + 1).days.from_now, date_end: (i + 2).days.from_now)
      organization.events << event
    end

    organization_queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      organization_queries << payload[:sql] if payload[:sql].start_with?('SELECT "organizations".* FROM "organizations" INNER JOIN "organization_events"')
    end

    begin
      get organization_url(short_name: organization.short_name)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_response :success
    assert_operator organization_queries.size, :<=, 1,
      "Expected at most 1 organization lookup query, got #{organization_queries.size}:\n#{organization_queries.join("\n")}"
  end

  test "shared event hides flag when another organization has display_flag disabled" do
    organization = organizations(:rotterdam_centre)
    other_organization = create(:organization, display_flag: false)
    event = create(:event, date_start: 5.days.from_now, date_end: 6.days.from_now, title: "Shared Event Title")
    organization.events << event
    other_organization.events << event

    get organization_url(short_name: organization.short_name)

    assert_response :success
    assert_select "#future-panel" do
      assert_select "a[data-turbo-frame='_top']", text: /Shared Event Title/ do
        assert_select "span.fi", count: 0
      end
    end
  end

  test "should render event tabs with future events, past events, and reports" do
    organization = create(:organization)
    future_event = create(:event, date_start: 5.days.from_now, date_end: 6.days.from_now, title: "Future Event Title")
    past_event = create(:event, date_start: 5.days.ago, date_end: 4.days.ago, title: "Past Event With Report")
    past_event_no_report = create(:event, date_start: 7.days.ago, date_end: 6.days.ago, title: "Past Event Without Report")
    report = create(:event_report, event: past_event, title: "Kongresa Raporto")

    organization.events << [future_event, past_event, past_event_no_report]

    get organization_url(short_name: organization.short_name)
    assert_response :success

    assert_select "#orgTabs" do
      assert_select "#future-tab", text: /Venontaj/
      assert_select "#past-tab", text: /Pasintaj/
      assert_select "#reports-tab", text: /Raportoj/
    end

    assert_select "turbo-frame#future_events_tab"
    assert_select "a[href=?]", root_url(o: organization.short_name), count: 0
    assert_select "turbo-frame#past_events_tab"
    assert_select "turbo-frame#reports_tab"

    assert_select "#past-panel" do
      assert_select "a[data-turbo-frame='_top']", text: /Past Event With Report/ do
        assert_select "i.fa-camera"
      end
    end

    assert_select "#reports-panel" do
      assert_select "a[href='#{report.url}']", text: /Kongresa Raporto/
    end
  end

  test "should fallback to default tab when unknown tab parameter is present" do
    organization = create(:organization)
    future_event = create(:event, date_start: 5.days.from_now, date_end: 6.days.from_now, title: "Future Event")
    organization.events << future_event

    get organization_url(short_name: organization.short_name, tab: :invalid_tab)
    assert_response :success

    assert_select "#future-tab.active"
    assert_select "#future-panel.show.active"
    assert_select "a[data-turbo-frame='_top']", text: /Future Event/
  end

  test "should activate future tab and paginate future events with venontaj_pagho parameter" do
    organization = create(:organization)
    22.times do |i|
      organization.events << create(:event, date_start: (i + 1).days.from_now, date_end: (i + 1).days.from_now + 1.day, title: "Future Event #{i + 1}")
    end

    get organization_url(short_name: organization.short_name, venontaj_pagho: 2)
    assert_response :success
    assert_select "#future-tab.active"
    assert_select "#future-panel" do
      assert_select "a[data-turbo-frame='_top']", count: 2
      assert_select "nav[aria-label]"
    end
  end

  test "should activate past tab and paginate past events with page parameter" do
    organization = create(:organization)
    22.times do |i|
      organization.events << create(:event, date_start: (i + 1).weeks.ago, date_end: (i + 1).weeks.ago + 1.day, title: "Past Event #{i + 1}")
    end

    get organization_url(short_name: organization.short_name, page: 2)
    assert_response :success
    assert_select "#past-tab.active"
    assert_select "#past-panel" do
      assert_select "a[data-turbo-frame='_top']", count: 2
      assert_select "nav[aria-label]"
    end
  end

  test "should activate reports tab and paginate reports with raportoj_pagho parameter" do
    organization = create(:organization)
    user = create(:user)

    22.times do |i|
      event = create(:event, date_start: (i + 1).weeks.ago, date_end: (i + 1).weeks.ago + 1.day, title: "Event #{i + 1}")
      create(:event_report, event: event, user: user, title: "Report #{i + 1}")
      organization.events << event
    end

    get organization_url(short_name: organization.short_name, raportoj_pagho: 2)
    assert_response :success

    assert_select "#reports-tab.active"
    assert_select "#reports-panel" do
      assert_select "[data-report-event-row]", count: 2
      assert_select "nav[aria-label]"
    end
  end

  test "should paginate reports tab to 20 records per page" do
    organization = create(:organization)
    user = create(:user)

    22.times do |i|
      event = create(:event, date_start: (i + 1).weeks.ago, date_end: (i + 1).weeks.ago + 1.day, title: "Event #{i + 1}")
      create(:event_report, event: event, user: user, title: "Report #{i + 1}")
      organization.events << event
    end

    get organization_url(short_name: organization.short_name, tab: :reports)
    assert_response :success

    assert_select "#reports-tab.active"
    assert_select "#reports-panel" do
      assert_select "[data-report-event-row]", count: 20
      assert_select "nav[aria-label]"
    end
  end

  test "does not render organization administration sidebar when user is not signed in" do
    organization = organizations(:rotterdam_centre)

    get organization_url(short_name: organization.short_name)
    assert_response :success

    assert_select "#organization_admin_sidebar", count: 0
    assert_select "#organization_main_column.tw\\:col-span-1"
  end

  test "renders organization administration sidebar when user is signed in" do
    organization = organizations(:rotterdam_centre)
    sign_in users(:user)

    get organization_url(short_name: organization.short_name)
    assert_response :success

    assert_select "#organization_admin_sidebar", text: /Administrantoj/
    assert_select "#organization_main_column.tw\\:lg\\:col-span-8"
  end

  test "does not render organization administration sidebar when inside iframe even if signed in" do
    organization = organizations(:rotterdam_centre)
    sign_in users(:user)

    get organization_url(short_name: organization.short_name, iframe: "true")
    assert_response :success

    assert_select "#organization_admin_sidebar", count: 0
    assert_select "#organization_main_column.tw\\:col-span-1"
  end

  test "includes SAMEORIGIN X-Frame-Options header by default when not in iframe" do
    organization = organizations(:rotterdam_centre)

    get organization_url(short_name: organization.short_name)
    assert_response :success
    assert_equal "SAMEORIGIN", response.headers["X-Frame-Options"]
  end

  test "removes X-Frame-Options header when iframe parameter is present" do
    organization = organizations(:rotterdam_centre)

    get organization_url(short_name: organization.short_name, iframe: "true")
    assert_response :success
    assert_nil response.headers["X-Frame-Options"]
  end

  test "should render show page and serve rasterized image when organization has an SVG logo" do
    organization = organizations(:rotterdam_centre)
    organization.logo.attach(
      io: File.open(Rails.root.join("test/fixtures/files/logo.svg")),
      filename: "logo.svg",
      content_type: "image/svg+xml"
    )

    get organization_url(short_name: organization.short_name)

    assert_response :success
    logo_img = css_select("img[width='128']").first
    assert_not_nil logo_img

    get logo_img["src"]
    follow_redirect! while response.redirect?

    assert_response :success
    assert_equal "image/png", response.media_type
  end
end
