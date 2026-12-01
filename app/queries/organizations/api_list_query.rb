# frozen_string_literal: true

module Organizations
  # Query object that lists organizations for API v3 with optional
  # case-insensitive country code filtering.
  #
  # @example List all organizations ordered by name
  #   Organizations::ApiListQuery.new.call
  #
  # @example Filter organizations by country code
  #   Organizations::ApiListQuery.new(country_code: "BR").call
  class ApiListQuery
    attr_reader :country_code

    # @param country_code [String, nil] optional 2-letter ISO country code
    def initialize(country_code: nil)
      @country_code = country_code.to_s.strip.presence
    end

    # Executes the query and returns an ordered ActiveRecord relation.
    #
    # @return [ActiveRecord::Relation<Organization>]
    def call
      relation = Organization.includes(:country).order(:name, :id)
      return relation if country_code.blank?

      relation.joins(:country).where("LOWER(countries.code) = ?", country_code.downcase)
    end
  end
end
