# frozen_string_literal: true

module Calendar
  module Providers
    # Builds a Yahoo Calendar link for an event.
    class Yahoo < AddToCalendarPresenter
      # Builds the Yahoo Calendar URL for the event.
      #
      # @return [String] the URL to add the event to Yahoo Calendar
      def url
        base_url = "https://calendar.yahoo.com/"
        params = {
          v: 60,
          view: "d",
          type: 20,
          title: event.title,
          st: event.date_start.utc.strftime("%Y%m%dT%H%M%SZ"),
          et: event.date_end.utc.strftime("%Y%m%dT%H%M%SZ"),
          desc: details,
          in_loc: location
        }

        build_url(base_url, params)
      end
    end
  end
end
