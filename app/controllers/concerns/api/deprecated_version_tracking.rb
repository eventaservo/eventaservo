# frozen_string_literal: true

module Api
  # Tracks requests to deprecated API versions (v1 and v2) and adds the
  # RFC 8594 +Deprecation: true+ HTTP response header.
  #
  # Including controllers must implement +#deprecated_api_version+ returning
  # a version string (e.g. +"v1"+ or +"v2"+) and optionally override
  # +#deprecated_api_user+ to expose the authenticated user.
  module DeprecatedVersionTracking
    extend ActiveSupport::Concern

    private

    # Adds the RFC 8594 +Deprecation: true+ header to the response.
    #
    # @return [void]
    def set_deprecation_header
      response.set_header("Deprecation", "true")
    end

    # Records deprecated API usage in Ahoy and writes a structured log entry.
    #
    # @return [void]
    def track_deprecated_api_usage
      api_user = deprecated_api_user
      properties = {
        api_version: deprecated_api_version,
        endpoint: request.path,
        method: request.request_method,
        user_id: api_user&.id,
        username: api_user&.username,
        user_agent: request.user_agent
      }

      begin
        ahoy.track "API Deprecated Version Used", properties
      rescue => e
        Rails.logger.warn("[API Deprecation] tracking failed: #{e.class}: #{e.message}")
      end

      Rails.logger.info(
        "[API Deprecation] api_version=#{properties[:api_version]} " \
        "method=#{properties[:method]} endpoint=#{properties[:endpoint].inspect} " \
        "user_id=#{properties[:user_id]} username=#{properties[:username].inspect} " \
        "user_agent=#{properties[:user_agent].inspect}"
      )
    end

    # Returns the authenticated user for deprecated API tracking.
    #
    # @return [User, nil]
    def deprecated_api_user
      @user || (respond_to?(:current_user, true) ? current_user : nil)
    end
  end
end
