# frozen_string_literal: true

module Api
  module V1
    class ApiController < ApplicationController
      include Api::DeprecatedVersionTracking

      acts_as_token_authentication_handler_for User
      before_action :set_deprecation_header
      before_action :require_authentication!
      before_action :track_deprecated_api_usage

      private

      # Requires an authenticated user for API v1 requests.
      #
      # @return [void]
      def require_authentication!
        throw(:warden, scope: :user) unless current_user.presence
      end

      # @return [String]
      def deprecated_api_version
        "v1"
      end
    end
  end
end
