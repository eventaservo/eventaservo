# frozen_string_literal: true

require "test_helper"

class Events::ByContinentController::ShowTest < ActionDispatch::IntegrationTest
  test "renders calendar for reta continent" do
    get events_by_continent_url(continent: "reta")
    assert_response :success
    assert_select "[data-controller='events-calendar']"
  end

  test "renders calendar turbo frame with today as default date for reta continent" do
    get events_by_continent_url(continent: "reta")
    assert_response :success
    assert_select "turbo-frame[data-date='#{Date.current.iso8601}']"
  end

  test "renders calendar for reta continent with given date param" do
    get events_by_continent_url(continent: "reta"), params: {date: "2026-06-01"}
    assert_response :success
    assert_select "turbo-frame[data-date='2026-06-01']"
  end

  test "prev navigation link points to 7 days before given date for reta continent" do
    get events_by_continent_url(continent: "reta"), params: {date: "2026-06-01"}
    assert_response :success
    assert_select "a[href*='2026-05-25']"
  end

  test "next navigation link points to 7 days after given date for reta continent" do
    get events_by_continent_url(continent: "reta"), params: {date: "2026-06-01"}
    assert_response :success
    assert_select "a[href*='2026-06-08']"
  end

  test "does not render calendar for non-reta continents" do
    get events_by_continent_url(continent: "europo")
    assert_response :success
    assert_select "[data-controller='events-calendar']", count: 0
  end

  test "pasintaj=1 lists past events on the continent" do
    recent = events(:past_event_danio_recent)
    older = events(:past_event_danio_older)

    get events_by_continent_url(continent: "europo", pasintaj: 1)

    assert_response :success
    assert_match recent.title, response.body
    assert_match older.title, response.body
  end

  test "pasintaj=1 hides the okazantaj/today section" do
    get events_by_continent_url(continent: "europo", pasintaj: 1)
    assert_response :success
    assert_no_match "okazas nuntempe", response.body
  end

  test "redirects to root with notice for invalid continent" do
    get events_by_continent_url(continent: "atlantido")
    assert_redirected_to root_path
    assert_equal "Ne estas eventoj en tiu kontinento", flash[:notice]
  end

  test "redirects to normalized continent path" do
    get events_by_continent_url(continent: "Europo")
    assert_redirected_to controller: "events/by_continent", action: "show", continent: "europo"
  end

  test "renders RSS feed for continent" do
    get events_by_continent_url(continent: "europo", format: :xml)
    assert_response :success
    assert_equal "application/xml", response.media_type
  end

  test "renders default kartaro view for non-reta continent with future events" do
    get events_by_continent_url(continent: "azio"),
      headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    assert_response :success
    assert_match events(:valid_event).title, response.body
  end

  test "renders with hodiau periodo filter" do
    get events_by_continent_url(continent: "azio", periodo: "hodiau"),
      headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    assert_response :success
  end

  test "renders with estontece periodo filter" do
    get events_by_continent_url(continent: "azio", periodo: "estontece"),
      headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    assert_response :success
  end

  test "renders with p7_tagojn periodo filter" do
    get events_by_continent_url(continent: "azio", periodo: "p7_tagojn"),
      headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    assert_response :success
  end

  test "renders with p30_tagojn periodo filter" do
    get events_by_continent_url(continent: "azio", periodo: "p30_tagojn"),
      headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    assert_response :success
  end

  test "hodiau filter includes evening event for New York visitor" do
    travel_to Time.utc(2026, 8, 14, 12, 0) do
      Event.create!(
        title: "Evening Event NA",
        description: "Test",
        city: "Reta",
        country_id: 1,
        online: true,
        format: :online,
        date_start: Time.zone.parse("2026-08-14 20:00:00"),
        date_end: Time.zone.parse("2026-08-14 21:00:00"),
        time_zone: "America/New_York",
        code: SecureRandom.hex(6),
        site: "https://test.example.com",
        user: users(:user)
      )

      cookies[:horzono] = "America/New_York"
      cookies[:vidmaniero] = "kartoj"
      get events_by_continent_url(continent: "reta", periodo: "hodiau")

      assert_response :success
      assert_match(/Evening Event NA/, response.body)
    end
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
      get events_by_continent_url(continent: country.continent.normalized),
        headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
    end

    assert_response :success
    assert_includes response.body, ERB::Util.html_escape(events.first.title)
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
        get events_by_continent_url(continent: country.continent.normalized, pasintaj: 1),
          headers: {"HTTP_COOKIE" => "vidmaniero=kartaro"}
      end
    end

    assert_response :success
    assert_includes response.body, ERB::Util.html_escape(events.first.title)
  end
end
