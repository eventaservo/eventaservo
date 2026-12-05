# frozen_string_literal: true

require "test_helper"

class Events::ByCountryController::ShowTest < ActionDispatch::IntegrationTest
  test "renders by_country page when visitor has a legacy timezone cookie" do
    country = countries(:denmark)

    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized),
      headers: {"HTTP_COOKIE" => "horzono=Europe/Kiev"}

    assert_response :success
    assert_equal "Europe/Kyiv", response.cookies["horzono"]
  end

  test "sets default view cookie on first visit without redirect" do
    country = countries(:denmark)

    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized)

    assert_response :success
    assert_equal "kartaro", response.cookies["vidmaniero"]
  end

  test "pasintaj=1 lists past events for the country" do
    country = countries(:denmark)
    recent = events(:past_event_danio_recent)
    older = events(:past_event_danio_older)

    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized, pasintaj: 1)

    assert_response :success
    assert_match recent.title, response.body
    assert_match older.title, response.body
  end

  test "pasintaj=1 orders past events newest first" do
    country = countries(:denmark)
    recent = events(:past_event_danio_recent)
    older = events(:past_event_danio_older)

    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized, pasintaj: 1)

    assert_response :success
    assert response.body.index(recent.title) < response.body.index(older.title),
      "Expected the more-recent past event to appear before the older one"
  end

  test "pasintaj=1 advances past events on page 2 for country listing" do
    country = countries(:germany)
    user = users(:user)

    newest = Event.create!(
      title: "Germana Plej Nova Evento",
      description: "Test",
      city: "Berlino",
      country: country,
      format: :onsite,
      date_start: 2.days.ago,
      date_end: 2.days.ago + 2.hours,
      time_zone: "Europe/Berlin",
      code: "de-past-newest",
      site: "https://test.example.com",
      user: user
    )

    14.times do |n|
      Event.create!(
        title: "Germana Meza Evento #{n + 1}",
        description: "Test",
        city: "Berlino",
        country: country,
        format: :onsite,
        date_start: (n + 3).days.ago,
        date_end: (n + 3).days.ago + 2.hours,
        time_zone: "Europe/Berlin",
        code: "de-past-mid-#{n + 1}",
        site: "https://test.example.com",
        user: user
      )
    end

    older = Event.create!(
      title: "Germana Plej Malnova Evento",
      description: "Test",
      city: "Berlino",
      country: country,
      format: :onsite,
      date_start: 20.days.ago,
      date_end: 20.days.ago + 2.hours,
      time_zone: "Europe/Berlin",
      code: "de-past-oldest",
      site: "https://test.example.com",
      user: user
    )

    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized, pasintaj: 1)

    assert_response :success
    assert_match newest.title, response.body
    assert_no_match older.title, response.body

    # Visiting with page: 2 stays on canonical URL and renders page 2 events
    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized, pasintaj: 1, page: 2)

    assert_response :success
    assert_match older.title, response.body
    assert_no_match newest.title, response.body

    # Visiting with legacy pagho: 2 redirects to canonical page: 2
    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized, pasintaj: 1, pagho: 2)

    assert_response :moved_permanently
    assert_redirected_to "#{events_by_country_url(continent: country.continent.normalized, country_name: country.name.normalized)}?pasintaj=1&page=2"
    follow_redirect!
    assert_response :success
    assert_match older.title, response.body
    assert_no_match newest.title, response.body
  end

  test "without pasintaj param the past events do not appear" do
    country = countries(:denmark)
    older = events(:past_event_danio_older)

    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized),
      headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}

    assert_response :success
    assert_no_match older.title, response.body
  end

  test "redirects to root when country does not exist" do
    get events_by_country_url(continent: "europo", country_name: "neekzistas")
    assert_redirected_to root_path
    assert_equal "Lando ne ekzistas en la datumbazo", flash[:error]
  end

  test "redirects to root for invalid continent" do
    get events_by_country_url(continent: "atlantido", country_name: "danio")
    assert_redirected_to root_path
    assert_equal "Ne estas eventoj en tiu kontinento", flash[:notice]
  end

  test "renders RSS feed for country" do
    country = countries(:denmark)
    get events_by_country_url(continent: country.continent.normalized,
      country_name: country.name.normalized, format: :xml)
    assert_response :success
    assert_equal "application/xml", response.media_type
  end

  test "hodiau filter includes evening event for New York visitor" do
    travel_to Time.utc(2026, 8, 14, 12, 0) do
      country = countries(:denmark)
      Event.create!(
        title: "Evening Event Denmark",
        description: "Test",
        city: "Kopenhago",
        country: country,
        format: :onsite,
        date_start: Time.zone.parse("2026-08-14 20:00:00"),
        date_end: Time.zone.parse("2026-08-14 21:00:00"),
        time_zone: "America/New_York",
        code: SecureRandom.hex(6),
        site: "https://test.example.com",
        user: users(:user)
      )

      cookies[:horzono] = "America/New_York"
      cookies[:vidmaniero] = "kartoj"
      get events_by_country_url(continent: country.continent.normalized, country_name: country.name.normalized,
        periodo: "hodiau")

      assert_response :success
      assert_match(/Evening Event Denmark/, response.body)
    end
  end

  test "does not raise OpenRedirectError when canonicalizing a malformed crawler path" do
    get "/atlantido/danio", params: {f: "1"}, env: {"PATH_INFO" => "/atlantido/&&(ft+=_.css(d,k+Ui[K],!0,N)),O"}

    assert_redirected_to root_path
  end

  test "past events view preloads organizations and tags without N+1 queries" do
    country = countries(:denmark)
    events = 3.times.map do |index|
      create(:event,
        city: "Kopenhago",
        country: country,
        date_start: (10 + index).days.ago,
        date_end: (9 + index).days.ago)
    end
    events.each { |event| event.organizations = [organizations(:rotterdam_centre), organizations(:sat)] }

    assert_no_queries_match(/"organization_events"\."event_id" = \$\d+/) do
      assert_no_queries_match(/"taggings"\."taggable_id" = \$\d+/) do
        get events_by_country_url(continent: country.continent.normalized,
          country_name: country.name.normalized,
          pasintaj: 1),
          headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
      end
    end

    assert_response :success
    assert_includes response.body, ERB::Util.html_escape(events.first.title)
  end

  test "past events view filtered by organization still displays all linked organizations" do
    country = countries(:denmark)
    events = 2.times.map do |index|
      create(:event,
        city: "Kopenhago",
        country: country,
        date_start: (10 + index).days.ago,
        date_end: (9 + index).days.ago)
    end
    events.each { |event| event.organizations = [organizations(:rotterdam_centre), organizations(:sat)] }

    assert_no_queries_match(/"organization_events"\."event_id" = \$\d+/) do
      get events_by_country_url(continent: country.continent.normalized,
        country_name: country.name.normalized,
        pasintaj: 1,
        o: organizations(:rotterdam_centre).short_name),
        headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    end

    assert_response :success
    assert_includes response.body, "+1"
  end

  test "today events preload organizations without N+1 queries" do
    country = countries(:denmark)
    events = 3.times.map do |index|
      create(:event,
        city: "Kopenhago",
        country: country,
        date_start: Time.current.beginning_of_day + (index + 1).hours,
        date_end: Time.current.beginning_of_day + (index + 2).hours)
    end
    events.each { |event| event.organizations = [organizations(:rotterdam_centre)] }

    assert_no_queries_match(/"organization_events"\."event_id" = \$\d+/) do
      get events_by_country_url(continent: country.continent.normalized,
        country_name: country.name.normalized),
        headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    end

    assert_response :success
    assert_includes response.body, ERB::Util.html_escape(events.first.title)
  end
end
