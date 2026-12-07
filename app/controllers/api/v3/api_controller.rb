# frozen_string_literal: true

module Api
  module V3
    # Base controller for API v3 endpoints.
    #
    # Inherits from {ActionController::API} for stateless Bearer-only JWT
    # authentication, returns English JSON error payloads, configures
    # PaperTrail auditing, and provides shared pagination and error helpers.
    class ApiController < ActionController::API
      include ActionController::ImplicitRender
      include Pagy::Method

      wrap_parameters false

      DEFAULT_PER_PAGE = 20
      MAX_PER_PAGE = 100

      AUTH_ERROR_MESSAGES = {
        token_missing: "Missing authentication token",
        token_invalid: "Invalid authentication token",
        token_expired: "Expired authentication token",
        account_inactive: "Account is disabled or unconfirmed"
      }.freeze

      ESPERANTO_VALIDATION_TRANSLATIONS = {
        "ne povas okazi antaŭ la komenca dato" => "cannot be before the start date",
        "retadreso aŭ retpoŝtadreso necesas" => "either site or email is required",
        "aŭ loko ne povas esti tute majuskla" => "cannot be all uppercase",
        "Dosier-formato ne valida" => "invalid file format"
      }.freeze

      around_action :use_english_locale
      before_action :authenticate_api_user!

      # Preserves ApplicationController's 503 JSON response when the database
      # connection pool is exhausted.
      rescue_from ActiveRecord::ConnectionTimeoutError do |exception|
        Sentry.capture_exception(exception)
        render json: {error: "Database connection timeout"}, status: :service_unavailable
      end

      # Handles requests to invalid API v3 endpoints.
      #
      # @return [void] Renders JSON with :not_found status (404)
      def not_found
        render json: {
          error: "Endpoint not found",
          documentation: "https://api.eventaservo.org"
        }, status: :not_found
      end

      private

      # Executes API v3 actions using the English locale so validation messages
      # are returned consistently in English.
      #
      # @yield the controller action
      # @return [void]
      def use_english_locale(&action)
        I18n.with_locale(:en, &action)
      end

      # Authenticates the incoming API v3 request using a Bearer JWT token
      # from the +Authorization+ header only.
      #
      # @return [void]
      def authenticate_api_user!
        token = extract_bearer_token
        return reject_auth(:token_missing, "API V3 Token Missing") if token.blank?

        decoded = decode_token(token)
        @user = decoded && ::User.unscoped.find_by(id: decoded[0]["id"])
        return reject_auth(:token_invalid, "API V3 Token Invalid") if @user.nil?
        return reject_auth(:token_expired, "API V3 Token Expired") if @user.jwt_token != token
        return reject_auth(:account_inactive, "API V3 Account Inactive", status: :forbidden) if @user.disabled? || !@user.confirmed?

        PaperTrail.request.whodunnit = @user.id.to_s
      end

      # Tracks an authentication failure in Ahoy and renders an English error JSON response.
      #
      # @param error_key [Symbol] authentication error key
      # @param event_name [String] Ahoy event name
      # @param status [Symbol] HTTP status symbol
      #
      # @return [void]
      def reject_auth(error_key, event_name, status: :unauthorized)
        ahoy.track event_name, kind: "api"
        render_auth_error(error_key, status:)
      end

      # Extracts the JWT token strictly from the +Authorization: Bearer <token>+ header.
      #
      # @return [String, nil] raw JWT string, if present
      def extract_bearer_token
        header = request.headers["Authorization"].to_s
        match = header.match(/\ABearer\s+(\S+)\z/i)
        match&.[](1)
      end

      # Decodes a HS256 JWT token, returning nil when decoding fails.
      #
      # @param token [String] raw JWT string
      #
      # @return [Array, nil] decoded JWT payload and header, or nil on error
      def decode_token(token)
        ::JWT.decode(token, Rails.application.credentials.dig(:jwt, :secret), true, algorithm: "HS256")
      rescue JWT::DecodeError
        nil
      end

      # Returns the authenticated API user's ID for PaperTrail auditing.
      #
      # @return [String, nil]
      def user_for_paper_trail
        @user&.id&.to_s
      end

      # Renders an English JSON authentication error response.
      #
      # @param error_key [Symbol] authentication error key
      # @param status [Symbol] HTTP status symbol
      #
      # @return [void]
      def render_auth_error(error_key, status:)
        render json: {error: AUTH_ERROR_MESSAGES.fetch(error_key, "Unauthorized")}, status:
      end

      # Computes the requested page size clamped between 1 and {MAX_PER_PAGE}.
      #
      # @return [Integer]
      def per_page_limit
        requested = params[:per_page].to_i
        return DEFAULT_PER_PAGE if requested <= 0

        [requested, MAX_PER_PAGE].min
      end

      # Renders a 403 Forbidden JSON error response.
      #
      # @return [void]
      def render_forbidden
        render json: {error: "You are not authorized to perform this action"}, status: :forbidden
      end

      # Renders a 422 Unprocessable Entity JSON error response with English details.
      #
      # @param details [Hash, String] validation error details
      #
      # @return [void]
      def render_validation_error(details)
        if details.is_a?(Hash)
          render json: {error: "Validation failed", details: translate_validation_details(details)}, status: :unprocessable_entity
        else
          render json: {error: details.to_s}, status: :unprocessable_entity
        end
      end

      # Translates legacy hardcoded Esperanto model validation messages into English.
      #
      # @param details [Hash] validation error details keyed by attribute
      #
      # @return [Hash] normalized English validation details
      def translate_validation_details(details)
        details.each_with_object({}) do |(key, messages), translated|
          target_key = (key.to_s == "Eventa") ? :base : key
          translated[target_key] ||= []
          Array(messages).each do |message|
            translated[target_key] << ESPERANTO_VALIDATION_TRANSLATIONS.fetch(message.to_s, message.to_s)
          end
        end
      end
    end
  end
end
