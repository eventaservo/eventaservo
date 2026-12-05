# frozen_string_literal: true

module Calendar
  module Providers
    # Builds a Google Calendar link for an event.
    class Google < AddToCalendarPresenter
      # Builds the Google Calendar URL for the event.
      #
      # @return [String] the URL to add the event to Google Calendar
      def url
        base_url = "https://www.google.com/calendar/render"

        params = {
          action: "TEMPLATE",
          text: event.title,
          dates: "#{event.date_start.utc.strftime("%Y%m%dT%H%M%SZ")}/#{event.date_end.utc.strftime("%Y%m%dT%H%M%SZ")}",
          details:,
          location:
        }

        build_url(base_url, params)
      end
    end
  end
end
