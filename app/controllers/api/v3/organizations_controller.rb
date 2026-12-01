# frozen_string_literal: true

module Api
  module V3
    # RESTful English JSON controller for listing organizations via API v3.
    class OrganizationsController < ApiController
      # Lists organizations ordered by name with pagination and optional
      # case-insensitive +country_code+ filtering.
      #
      # @return [void]
      def index
        ahoy.track "API V3 List Organizations", kind: "api"

        relation = ::Organizations::ApiListQuery.new(country_code: params[:country_code]).call
        @pagy, @organizations = pagy(relation, limit: per_page_limit)
      end
    end
  end
end
