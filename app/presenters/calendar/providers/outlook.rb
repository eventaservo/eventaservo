# frozen_string_literal: true

module Calendar
  module Providers
    # Builds an Outlook.com Calendar link for an event.
    class Outlook < AddToCalendarPresenter
      # Builds the Outlook.com Calendar URL for the event.
      #
      # @return [String] the URL to add the event to Outlook Calendar
      def url
        base_url = "https://outlook.live.com/calendar/0/deeplink/compose"
        params = {
          path: "/calendar/action/compose",
          rru: "addevent",
          subject: event.title,
          startdt: event.date_start.utc.iso8601,
          enddt: event.date_end.utc.iso8601,
          body: details,
          location:
        }

        build_url(base_url, params)
      end
    end
  end
end
