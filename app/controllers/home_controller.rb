# frozen_string_literal: true

class HomeController < ApplicationController
  include CalendarData
  include FilterCanonicalization

  before_action :set_default_view_mode, only: :index

  # Displays the home page with upcoming events, continent counts, and ads.
  #
  # Only HTML responses are supported; requests negotiating other formats
  # (e.g. JSON, ICS, plain text, SVG) receive +406 Not Acceptable+ before
  # running queries or rendering partials.
  #
  # @return [void]
  def index
    respond_to do |format|
      format.html do
        ahoy.track "Homepage"

        @events = build_events_scope
        @future_events = Event.venontaj(current_timezone)
        if params[:o].present?
          @future_events = @future_events.joins(:organizations).where("organizations.short_name = ?", params[:o])
        end

        cache_key = ["continent_counts", params.permit(:o, :s, :t, :periodo).to_h, Event.maximum(:updated_at),
          current_timezone, (current_timezone ? Time.current.in_time_zone(current_timezone).to_date : Date.current)]
        @continents = Rails.cache.fetch(cache_key, expires_in: 1.hour) do
          # Sidebar counts always show future events, regardless of the active periodo filter.
          Events::ContinentCountsQuery.new(scope: @events.venontaj(current_timezone)).call
        end

        if calendar_view?
          @events = @events.includes(:country, :organizations)
          prepare_calendar_data
        else
          @today_events = @events.today(current_timezone).includes(:country, :organizations, :tags)
          @events = @events.not_today(current_timezone).includes(:country, :organizations, :tags)
        end

        # Ads are random per visit; caching the rendered HTML keeps RANDOM(), the
        # attachment eager load and the variant generation off the hot path.
        ad_ids = Rails.cache.fetch("home_ad_ids_v1", expires_in: 1.minute) { Ad.active.pluck(:id).sample(4) }
        @ads_html = Rails.cache.fetch(["home_ads_html_v1", ad_ids], expires_in: 1.minute) do
          ads = Ad.with_attached_image.where(id: ad_ids).to_a.sort_by { |ad| ad_ids.index(ad.id) }
          helpers.sanitize(
            render_to_string(partial: "home/ads", locals: {ads: ads}, formats: [:html]),
            tags: %w[div a img br],
            attributes: %w[class href src width height alt loading]
          )
        end

        unless cookies[:vidmaniero].in?(%w[kalendaro mapo]) || native_calendar_frame_request?
          cookies[:vidmaniero] = {value: "kalendaro", expires: 2.weeks, secure: true}
          redirect_to root_path(params.permit(:date))
        end
      end
      format.all { head :not_acceptable }
    end
  end

  def anoncoj
    ahoy.track "Visit Anoncoj"

    @eventoj = Event.conferences_and_competitions.venontaj(current_timezone)
  end

  # Displays the teachers and speakers directory.
  #
  # When filters are present, shows matching results.
  # When no filter is applied, shows one random teacher and one random speaker.
  #
  # @return [void]
  def instruistoj_kaj_prelegantoj
    ahoy.track "Visit Instruantoj kaj Prelegantoj"

    @countries = Country.joins(:users).merge(User.teachers.or(User.speakers)).distinct.order(:name)

    result = Users::TeachersAndSpeakersQuery.new(
      name: params[:name], country_id: params[:country_id],
      level: params[:level], keyword: params[:keyword]
    ).call

    @filtering = result.filtering?
    @instruistoj = result.instruistoj
    @prelegantoj = result.prelegantoj
  end

  # Renders the privacy policy and software license in HTML or plain text.
  #
  # @return [void]
  def privateco
    ahoy.track "Visit Privateco"

    respond_to do |format|
      format.html
      format.text do
        render plain: helpers.read_localized_markdown("PRIVACY"), layout: false
      end
    end
  end

  # Renders the terms of service in HTML or plain text.
  #
  # @return [void]
  def terms
    respond_to do |format|
      format.html
      format.text do
        render plain: helpers.read_localized_markdown("TERMS"), layout: false
      end
    end
  end

  def prie
    ahoy.track "Visit Prie"
  end

  def robots
    ahoy.track "Read /robots.txt"

    robots =
      if Rails.env.production?
        File.read(Rails.root + "config/robots.production.txt")
      else
        File.read(Rails.root + "config/robots.staging.txt")
      end
    render plain: robots, layout: false, content_type: "text/plain"
  end

  # Listigas la eventojn por montri per la kalendara vidmaniero
  #
  def events
    redirect_to root_path unless access_from_server

    @horzono = cookies[:horzono]
    @events = Event.not_cancelled.regular.includes(:country)
    @events = @events.by_dates(from: params[:start], to: params[:end])
    @events = @events.by_continent(params[:continent]) if params[:continent].present?
    @events = @events.by_country_name(params[:country]) if params[:country].present?
    @events = @events.by_city(params[:city]) if params[:city].present?
    @events = @events.by_organization(params[:o]) if params[:o].present?

    if params[:s].present?
      @events = @events.with_tags(params[:s].split(",").map(&:to_i))
    end

    @events = Event.includes(:country).by_username(params[:username]) if params[:username].present?
  end

  # Number of events published in the RSS feed. Feed readers only need the
  # nearest upcoming events: rendering every future event produced a ~350 KB
  # document with hundreds of items and ~1.2 s of view time per request.
  FEED_LIMIT = 100

  # How long a rendered feed document is reused before being rebuilt.
  FEED_CACHE_TTL = 5.minutes

  def feed
    ahoy.track "Rendered feed"

    respond_to do |format|
      format.xml do
        response.headers["Cache-Control"] = "public, max-age=#{FEED_CACHE_TTL.to_i}"
        render xml: cached_feed_xml
      end
      format.all { head :not_acceptable }
    end
  end

  # Persists the visitor's preferred view style as a cookie and redirects home.
  #
  # Ignores browser/Turbo prefetch requests so hovering over the view-style link
  # never mutates the +vidmaniero+ cookie in the background.
  #
  # @return [void]
  def view_style
    return head :no_content if prefetch_request?

    cookies[:vidmaniero] = {value: params[:view_style], expires: 1.year, secure: true}
    redirect_to root_path
  end

  # Persists the user's nearby-cities display preference as a cookie.
  #
  # Writes +cookies[:nearby]+ with a 2-week expiry and redirects back to the
  # referring page. Accepts +/nearby/on+ (show) and +/nearby/off+ (hide).
  # Ignores browser/Turbo prefetch requests to avoid unintended cookie mutations.
  #
  # @return [void]
  def nearby
    return head :no_content if prefetch_request?

    cookies[:nearby] = {value: (params[:state] == "on") ? "1" : "0", expires: 2.weeks, secure: true}
    redirect_back_or_to root_path
  end

  # Renders the global search page with organizations, events, users and videos.
  #
  # Event results accept three optional filters: +pasintaj+ (include past
  # events), +nuligitaj+ (include cancelled events) and the +from+/+to+ date
  # window. Upcoming events are listed closest first; when +pasintaj+ is
  # enabled the most recent past events come first instead.
  #
  # @return [void]
  def search
    @search_term = params[:query]&.strip
    if @search_term.blank? || @search_term.length < 3
      @search_is_valid = false
    else
      @search_is_valid = true

      @organizations = Organization.includes(:country).search(@search_term).order(:name)
      @users = User.includes(:country).search(@search_term)
      @videos = Video.includes(:evento).search(@search_term)

      @search_from = search_filter_date(params[:from])
      @search_to = search_filter_date(params[:to])

      @events = Event.includes(%i[country participants organizations]).search(@search_term)
      @events = @events.future_and_just_finished if params[:pasintaj].nil?
      @events = @events.not_cancelled if params[:nuligitaj].nil?
      @events = filter_events_by_period(@events)
      @events = @events.order(date_start: params[:pasintaj].present? ? :desc : :asc)
    end
  end

  def versio
    render plain: Eventaservo::Application::VERSION
  end

  # Force an error for testing purposes
  #
  # +GET /dev/error+
  def error
    raise "This is a test error"
  end

  private

  # Renders the RSS document, reusing the cached copy while its content is unchanged.
  #
  # Crawlers and feed readers poll +/rss.xml+ several times per hour; the
  # document only changes when an event or an attachment changes, so rendering
  # it once per cache window removes the repeated cost.
  #
  # The feed is public and advertises +xml:lang+ "eo", so it is always rendered in
  # the default locale: administrators can switch locale through +?locale=+ or the
  # +locale+ cookie, and a translated document must never reach the shared cache.
  #
  # @return [String] rendered RSS XML
  def cached_feed_xml
    I18n.with_locale(I18n.default_locale) do
      Rails.cache.fetch(feed_cache_key, expires_in: FEED_CACHE_TTL) do
        @events = feed_events.to_a
        render_to_string(template: "home/feed", formats: [:xml], layout: false)
      end
    end
  end

  # Builds the cache key parts that change when the feed content changes.
  #
  # +base_url+ keeps documents rendered for different hosts/schemes apart, since
  # the feed embeds absolute URLs. Timestamps keep microsecond precision, so two
  # edits inside the same second still produce different keys. +count+ catches
  # inserts and deletes done with +insert_all+/+update_all+ (importers), which do
  # not touch +updated_at+.
  #
  # @return [Array<String, Integer, nil>] cache key parts
  def feed_cache_key
    scope = Event.venontaj.not_cancelled
    ["events_feed_v1",
      request.base_url,
      scope.maximum(:updated_at)&.utc&.iso8601(6),
      scope.count,
      ActiveStorage::Attachment.where(record_type: "Event").maximum(:created_at)&.utc&.iso8601(6)]
  end

  # Builds the scope of events published in the feed: the nearest upcoming,
  # non-cancelled events, with countries and uploads preloaded.
  #
  # @return [ActiveRecord::Relation] limited relation ordered by start date
  def feed_events
    Event.includes([:country, {uploads_attachments: {blob: :variant_records}}])
      .venontaj
      .not_cancelled
      .order(:date_start)
      .limit(FEED_LIMIT)
  end

  # Parses one optional search date filter parameter.
  #
  # Blank or invalid values are ignored instead of raising so a mistyped query
  # string never breaks the search page.
  #
  # @param value [String, nil] date in ISO 8601 format (+YYYY-MM-DD+)
  # @return [Date, nil]
  def search_filter_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  # Restricts the search event relation to the +from+/+to+ window.
  #
  # Both bounds come from +@search_from+/+@search_to+ and are optional and
  # inclusive. An event starting before +from+ but still running inside the
  # window is kept, matching +Event.by_dates+ semantics.
  #
  # @param events [ActiveRecord::Relation<Event>] the search event relation
  # @return [ActiveRecord::Relation<Event>]
  def filter_events_by_period(events)
    if @search_from
      events = events.where("date_start >= :from OR date_end >= :from", from: @search_from.beginning_of_day)
    end
    if @search_to
      events = events.where("date_start <= :to", to: @search_to.end_of_day)
    end
    events
  end

  def access_from_server
    request.headers["SERVER_NAME"].in? %w[testservilo.eventaservo.org staging.eventaservo.org
      eventaservo.org localhost 127.0.0.1]
  end

  # Builds the base +@events+ scope for the home page.
  #
  # Calendar mode uses a broader scope (non-cancelled, no date restriction)
  # so that past-week navigation works. Other view modes use +venontaj+.
  # The +periodo+ param overrides both when present.
  #
  # Reads +params[:periodo]+, +params[:o]+, +params[:s]+, +params[:t]+,
  # and +cookies[:vidmaniero]+ to compose the scope.
  #
  # @note Duplicated in {EventsController} — keep both in sync.
  # @return [ActiveRecord::Relation]
  def build_events_scope
    base = case params[:periodo]
    when "hodiau" then Event.today(current_timezone)
    when "p7_tagojn" then Event.in_7days(current_timezone)
    when "p30_tagojn" then Event.in_30days(current_timezone)
    when "estontece" then Event.after_30days(current_timezone)
    else
      calendar_view? ? Event.not_cancelled : Event.venontaj(current_timezone)
    end

    Events::FilterQuery.new(
      scope: base.includes(:organization_events).regular,
      organization: params[:o],
      tag_ids: params[:s]&.split(",")&.map(&:to_i) || [],
      duration_type: params[:t]
    ).call
  end

  # Sets the default view mode cookie when the visitor has none or an invalid one.
  #
  # Keeps the +vidmaniero+ cookie untouched when it already holds one of the
  # accepted values (+kartoj+, +kalendaro+, +mapo+); otherwise defaults it to
  # +kalendaro+ for two weeks. Runs as a before action on the home index.
  #
  # @return [void]
  def set_default_view_mode
    return if cookies[:vidmaniero].in? %w[kartoj kalendaro mapo]

    cookies[:vidmaniero] = {value: "kalendaro", expires: 2.weeks, secure: true}
  end

  # Returns whether the home page should render the native calendar view.
  #
  # @return [Boolean]
  def calendar_view?
    cookies[:vidmaniero] == "kalendaro" || native_calendar_frame_request?
  end

  # Returns whether the request explicitly targets the +native-calendar+ Turbo Frame.
  #
  # @return [Boolean]
  def native_calendar_frame_request?
    turbo_frame_request_id == "native-calendar"
  end

  # Returns whether the incoming request is a browser or Turbo prefetch.
  #
  # @return [Boolean]
  def prefetch_request?
    purpose = request.headers["X-Sec-Purpose"] ||
      request.headers["Sec-Purpose"] ||
      request.headers["Purpose"]
    purpose.to_s.downcase.include?("prefetch")
  end

  # Returns the fifteen countries with the most registered events.
  #
  # The aggregation lives in +Events::TopCountriesCountQuery+ so the chart
  # series is a unit of its own instead of another private step of this
  # controller.
  #
  # @return [Hash{Symbol => Array<String>, Array<Integer>}] +:countries+ with
  #   the country names and +:counts+ with the matching event counts
  #
  # @see Events::TopCountriesCountQuery
  def top_countries_event_counts
    Events::TopCountriesCountQuery.new.call
  end

  # Cumulative registered users at the end of each of the last twelve months.
  #
  # The calculation lives in +Users::RegisteredCountsCalculator+ so that the
  # growth series is a unit of its own instead of another private step of this
  # controller.
  #
  # @return [Hash{Symbol => Array}] +:months+ with the chart labels and
  #   +:counts+ with the cumulative user counts
  #
  # @see Users::RegisteredCountsCalculator
  def registered_users_counts
    Users::RegisteredCountsCalculator.new.call
  end

  # Builds the registered events chart data: cumulative counts per month.
  #
  # Each position counts the events created up to that month's last day, so the
  # series is cumulative and the last position is the total number of events. The
  # +:monatoj+/+:kvantoj+ keys are the chart data contract and are kept as is.
  #
  # @return [Hash{Symbol => Array<String>, Array<Integer>}] +:monatoj+ with the
  #   twelve month labels and +:kvantoj+ with the cumulative counts
  def registered_events_counts
    quantity = []
    quantity << Event.where("created_at <= ?", (Time.zone.today - 11.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 10.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 9.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 8.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 7.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 6.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 5.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 4.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 3.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 2.months).end_of_month).count
    quantity << Event.where("created_at <= ?", (Time.zone.today - 1.month).end_of_month).count
    quantity << Event.where("created_at <= ?", Time.zone.today.end_of_month).count

    {monatoj: last_12_months_label, kvantoj: quantity}
  end

  # Counts events for each calendar month based on their start or end date.
  #
  # @return [Hash{Symbol => Array<String, Integer>}] month labels and their event counts
  def events_by_month_counts
    monatoj = %w[
      Jan
      Feb
      Mar
      Apr
      Maj
      Jun
      Jul
      Aŭg
      Sep
      Okt
      Nov
      Dec
    ]

    quantity = []
    (1..12).each do |month|
      quantity << Event.where("extract(month from date_start) = :month OR extract(month from date_end) = :month",
        month: month).count
    end

    {monatoj: monatoj, kvantoj: quantity}
  end

  # Builds the monthly online and offline event count series for the last
  # twelve months.
  #
  # The calculation lives in +Events::OnlineOfflineCountsCalculator+ so that
  # the chart series stays a unit of its own instead of a private step of this
  # controller.
  #
  # @return [Hash{Symbol => Array}] +:events+ with one entry per event format
  #   and +:x_axis+ with the twelve month labels
  #
  # @see Events::OnlineOfflineCountsCalculator
  def online_offline_events_counts
    Events::OnlineOfflineCountsCalculator.new.call
  end
end
