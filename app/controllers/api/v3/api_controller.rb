# frozen_string_literal: true

module Api
  module V3
    # Base controller for API v3 endpoints.
    #
    # Enforces Bearer-only JWT authentication, returns English JSON error
    # payloads, configures PaperTrail auditing, and provides shared pagination
    # and error rendering helpers.
    class ApiController < ApplicationController
      DEFAULT_PER_PAGE = 20
      MAX_PER_PAGE = 100

      AUTH_ERROR_MESSAGES = {
        token_missing: "Missing authentication token",
        token_invalid: "Invalid authentication token",
        token_expired: "Expired authentication token",
        account_inactive: "Account is disabled or unconfirmed"
      }.freeze

      skip_before_action :verify_authenticity_token

      before_action :authenticate_api_user!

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

      # Authenticates the incoming API v3 request using a Bearer JWT token
      # from the +Authorization+ header only.
      #
      # @return [void]
      def authenticate_api_user!
        token = extract_bearer_token

        if token.blank?
          ahoy.track "API V3 Token Missing", kind: "api"
          render_auth_error(:token_missing, status: :unauthorized) and return
        end

        decoded = decode_token(token)
        if decoded.nil?
          ahoy.track "API V3 Token Invalid", kind: "api"
          render_auth_error(:token_invalid, status: :unauthorized) and return
        end

        @user = ::User.unscoped.find_by(id: decoded[0]["id"])

        if @user.nil?
          ahoy.track "API V3 Token Invalid", kind: "api"
          render_auth_error(:token_invalid, status: :unauthorized) and return
        end

        if @user.jwt_token != token
          ahoy.track "API V3 Token Expired", kind: "api"
          render_auth_error(:token_expired, status: :unauthorized) and return
        end

        if @user.disabled? || !@user.confirmed?
          ahoy.track "API V3 Account Inactive", kind: "api"
          render_auth_error(:account_inactive, status: :forbidden) and return
        end

        PaperTrail.request.whodunnit = @user.id.to_s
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

      # Renders a 422 Unprocessable Entity JSON error response.
      #
      # @param details [Hash, String] validation error details
      #
      # @return [void]
      def render_validation_error(details)
        if details.is_a?(Hash)
          render json: {error: "Validation failed", details:}, status: :unprocessable_entity
        else
          render json: {error: details.to_s}, status: :unprocessable_entity
        end
      end
    end
  end
end
