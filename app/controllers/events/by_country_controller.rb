# frozen_string_literal: true

# Controller for browsing events by country.
#
# Handles the +/:continent/:country_name+ route, listing events filtered
# by country. Supports card and map view modes.
class Events::ByCountryController < ApplicationController
  include EventBrowsing

  helper EventsHelper

  before_action :validate_continent
  before_action :set_country

  def show
    redirect_to(root_path, flash: {error: I18n.t("flash.countries.not_in_database")}) && return if @country.nil?

    respond_to do |format|
      format.xml do
        ahoy.track "RSS feed by country", country: @country.code
        render_rss_feed(scope: Event.by_country_id(@country.id))
      end

      format.html do
        if params[:pasintaj].present?
          setup_past_events_by_country
        else
          unless cookies[:vidmaniero].in? %w[kartaro mapo]
            cookies[:vidmaniero] = {value: "kartaro", expires: 2.weeks, secure: true}
          end

          @events = build_events_scope
          @future_events = Event.includes(:country).by_country_id(@country.id).venontaj(current_timezone)
          @cities = Events::CityCountsQuery.new(scope: @events.venontaj(current_timezone).by_country_id(@country.id)).call
          @today_events = @events.today(current_timezone).includes(:country).preload(:organizations).by_country_id(@country.id)
          @events = @events.not_today(current_timezone).includes(:country).by_country_id(@country.id)

          setup_card_pagination
        end
      end
    end
  end

  private

  # Sets up the view assigns for the past-events listing on +show+ (country).
  #
  # Turns on past mode, scopes +@events+ to past events for the given country,
  # empties the future and today collections, computes the city counts for
  # past events, and paginates the result ordered newest-first.
  #
  # @return [Array(Pagy, Array<Event>)] the pagination object and paginated
  #   events, destructured into +@pagy+ and +@events+
  def setup_past_events_by_country
    @past_mode = true
    @events = build_events_scope
    @future_events = Event.none
    @today_events = Event.none
    @cities = Events::CityCountsQuery.new(
      scope: Event.pasintaj.by_country_id(@country.id)
    ).call
    @pagy, @events = pagy(
      @events.by_country_id(@country.id).includes(:country).preload(:organizations, :tags).order(date_start: :desc)
    )
  end
end
