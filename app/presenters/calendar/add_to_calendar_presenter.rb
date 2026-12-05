# frozen_string_literal: true

module Calendar
  # This is the constructor class to generate the links for a event, based on a provider.
  #
  # @example ICS File
  #   Calendar::AddToCalendarPresenter.new(event:, provider: :ics_file).url
  #     => https://example.com/events/123.ics
  #
  # @example Google
  #   Calendar::AddToCalendarPresenter.new(event:, provider: :google).url
  #     => https://www.google.com/calendar/render?action=TEMPLATE&text=Event+title&dates=20220101T000000Z/20220101T000000Z&details=Event+description&location=Event+location
  #
  # To add new providers, you need to create a new class in the Calendar::Providers namespace that
  # implements the +url+ method.
  class AddToCalendarPresenter
    include Rails.application.routes.url_helpers

    attr_reader :event, :provider

    # Creates a calendar presenter for an event and provider.
    #
    # @param event [Event] the event to generate a calendar link for
    # @param provider [Symbol] the calendar provider identifier
    #
    # @return [Calendar::AddToCalendarPresenter] the new presenter instance
    def initialize(event:, provider:)
      @event = event
      @provider = provider
    end

    # Builds the provider-specific URL to add the event to a calendar.
    #
    # @return [String] the URL to add the event to the calendar
    def url
      klass = "Calendar::Providers::#{provider.to_s.classify}".constantize

      klass.new(event:, provider:).url
    end

    # Builds the event description text for the calendar entry.
    #
    # @return [String] the event URL followed by its description
    def details
      event_url(code: event.code) +
        "\n\n" +
        event.description
    end

    # Returns the physical address of the event, or its URL if online.
    #
    # @return [String] the event location
    def location
      event.full_address.presence || event_url(code: event.code)
    end

    private

    # Appends form-encoded query parameters to a base URL.
    #
    # Avoids `URI::Generic#query=`, whose negative-lookahead validation regex can
    # raise `Regexp::TimeoutError` on already-encoded query strings.
    #
    # @param base_url [String] the base URL without a query string
    # @param params [Hash] query parameters to encode
    #
    # @return [String] the complete URL with encoded query parameters
    def build_url(base_url, params)
      query = URI.encode_www_form(params)
      query.empty? ? base_url : "#{base_url}?#{query}"
    end
  end
end
