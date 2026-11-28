# frozen_string_literal: true

module Events
  # Query object that validates and applies composable API filters to list
  # non-deleted events.
  #
  # By default, returns all non-deleted events ordered by +date_start ASC+.
  # When +manageable+ is +"true"+, restricts results to events the authenticated
  # user can manage via {Events::ManageableByUserQuery}.
  #
  # @example List all events in May 2026
  #   result = Events::ApiListQuery.new(user: current_user, params: {month: "2026-05"}).call
  #   result.valid?   # => true
  #   result.relation # => ActiveRecord::Relation<Event>
  class ApiListQuery
    ALLOWED_STATUSES = %w[upcoming past all].freeze
    ALLOWED_ORDERS = %w[asc desc].freeze
    DATE_REGEX = /\A\d{4}-\d{2}-\d{2}\z/
    MONTH_REGEX = /\A\d{4}-\d{2}\z/

    # Encapsulates the query result and any parameter validation errors.
    Result = Struct.new(:relation, :errors) do
      # @return [Boolean] true when no validation errors occurred
      def valid?
        errors.empty?
      end
    end

    attr_reader :user, :params

    # @param user [User] the authenticated API user
    # @param params [Hash] filter and ordering parameters
    def initialize(user:, params: {})
      @user = user
      @params = params.to_h.symbolize_keys
    end

    # Validates parameters and returns a {Result} containing the filtered
    # relation or validation errors.
    #
    # @return [Events::ApiListQuery::Result]
    def call
      errors = Hash.new { |hash, key| hash[key] = [] }

      manageable = parse_boolean(:manageable, errors)
      online = parse_boolean(:online, errors)
      cancelled = parse_boolean(:cancelled, errors)
      status = parse_enum(:status, ALLOWED_STATUSES, "all", errors)
      order = parse_enum(:order, ALLOWED_ORDERS, "asc", errors)
      date_range = parse_date_filters(errors)

      return Result.new(relation: Event.none, errors:) if errors.any?

      relation = build_base_relation(manageable:, status:)
      relation = apply_date_range(relation, date_range)
      relation = apply_organization_filter(relation)
      relation = apply_username_filter(relation)
      relation = apply_country_code_filter(relation)
      relation = apply_boolean_filters(relation, online:, cancelled:)
      relation = apply_ordering(relation, order)

      Result.new(relation:, errors: {})
    end

    private

    # Parses an optional boolean query parameter (+"true"+ or +"false"+).
    #
    # @param key [Symbol] parameter key
    # @param errors [Hash] mutable error collector
    #
    # @return [Boolean, nil] parsed boolean, or nil when omitted/invalid
    def parse_boolean(key, errors)
      raw = params[key]
      return nil if raw.nil? || raw.to_s.strip.empty?

      case raw.to_s.strip.downcase
      when "true"
        true
      when "false"
        false
      else
        errors[key] << "must be 'true' or 'false'"
        nil
      end
    end

    # Parses an optional enum query parameter with a default value.
    #
    # @param key [Symbol] parameter key
    # @param allowed [Array<String>] accepted values
    # @param default [String] fallback value when omitted
    # @param errors [Hash] mutable error collector
    #
    # @return [String] validated value or default
    def parse_enum(key, allowed, default, errors)
      raw = params[key]
      return default if raw.nil? || raw.to_s.strip.empty?

      value = raw.to_s.strip.downcase
      unless allowed.include?(value)
        errors[key] << "must be one of: #{allowed.join(", ")}"
        return default
      end

      value
    end

    # Parses and validates +month+, +date_from+, and +date_to+ parameters.
    #
    # @param errors [Hash] mutable error collector
    #
    # @return [Hash{Symbol => Date, nil}] resolved +:from+ and +:to+ dates
    def parse_date_filters(errors)
      month_raw = params[:month].to_s.strip
      from_raw = params[:date_from].to_s.strip
      to_raw = params[:date_to].to_s.strip

      if month_raw.present?
        return reject_conflicting_month(errors) if from_raw.present? || to_raw.present?

        return parse_month(month_raw, errors)
      end

      parse_date_range(from_raw, to_raw, errors)
    end

    # Records a conflict error when +month+ is combined with +date_from+ or +date_to+.
    #
    # @param errors [Hash] mutable error collector
    #
    # @return [Hash{Symbol => nil}]
    def reject_conflicting_month(errors)
      errors[:month] << "cannot be combined with date_from or date_to"
      {from: nil, to: nil}
    end

    # Parses +date_from+ and +date_to+ and verifies ordering.
    #
    # @param from_raw [String] raw start date string
    # @param to_raw [String] raw end date string
    # @param errors [Hash] mutable error collector
    #
    # @return [Hash{Symbol => Date, nil}]
    def parse_date_range(from_raw, to_raw, errors)
      from_date = parse_date(:date_from, from_raw, errors)
      to_date = parse_date(:date_to, to_raw, errors)

      if from_date && to_date && from_date > to_date
        errors[:date_to] << "must be on or after date_from"
      end

      {from: from_date, to: to_date}
    end

    # Parses a +YYYY-MM+ month string into its first and last dates.
    #
    # @param raw [String] raw month parameter
    # @param errors [Hash] mutable error collector
    #
    # @return [Hash{Symbol => Date, nil}]
    def parse_month(raw, errors)
      unless raw.match?(MONTH_REGEX)
        errors[:month] << "must be a valid month in YYYY-MM format"
        return {from: nil, to: nil}
      end

      year, month = raw.split("-").map(&:to_i)
      first_day = Date.new(year, month, 1)
      {from: first_day, to: first_day.end_of_month}
    rescue Date::Error
      errors[:month] << "must be a valid month in YYYY-MM format"
      {from: nil, to: nil}
    end

    # Parses a +YYYY-MM-DD+ date string.
    #
    # @param key [Symbol] parameter key
    # @param raw [String] raw date parameter
    # @param errors [Hash] mutable error collector
    #
    # @return [Date, nil]
    def parse_date(key, raw, errors)
      return nil if raw.empty?

      unless raw.match?(DATE_REGEX)
        errors[key] << "must be a valid date in YYYY-MM-DD format"
        return nil
      end

      Date.iso8601(raw)
    rescue Date::Error
      errors[key] << "must be a valid date in YYYY-MM-DD format"
      nil
    end

    # Builds the initial event relation with eager-loaded associations and
    # optional manageable/status scoping.
    #
    # @param manageable [Boolean, nil]
    # @param status [String]
    #
    # @return [ActiveRecord::Relation<Event>]
    def build_base_relation(manageable:, status:)
      if manageable
        return Events::ManageableByUserQuery.new(user:, status:).call.reorder(nil)
      end

      relation = Event.includes(:country, :user, :organizations, :tags, :rich_text_enhavo)
      case status
      when "upcoming"
        relation.venontaj
      when "past"
        relation.pasintaj
      else
        relation
      end
    end

    # Applies inclusive overlap date filtering for closed or open ranges.
    #
    # @param relation [ActiveRecord::Relation<Event>]
    # @param date_range [Hash{Symbol => Date, nil}]
    #
    # @return [ActiveRecord::Relation<Event>]
    def apply_date_range(relation, date_range)
      from_date = date_range[:from]
      to_date = date_range[:to]

      if from_date && to_date
        relation.by_dates(from: from_date.beginning_of_day.utc, to: to_date.end_of_day.utc)
      elsif from_date
        relation.where("events.date_start >= :from OR events.date_end >= :from", from: from_date.beginning_of_day.utc)
      elsif to_date
        relation.where("events.date_start <= :to", to: to_date.end_of_day.utc)
      else
        relation
      end
    end

    # Filters events by one or more comma-separated organization short names
    # using a subquery so eager-loaded organizations on returned events remain
    # complete.
    #
    # @param relation [ActiveRecord::Relation<Event>]
    #
    # @return [ActiveRecord::Relation<Event>]
    def apply_organization_filter(relation)
      raw = params[:organization].to_s.strip
      return relation if raw.empty?

      short_names = raw.split(",").map { |name| name.strip.downcase }.reject(&:blank?)
      return relation if short_names.empty?

      event_ids = OrganizationEvent
        .joins(:organization)
        .where("LOWER(organizations.short_name) IN (?)", short_names)
        .select(:event_id)

      relation.where(id: event_ids)
    end

    # Filters events by organizer username (case-insensitive).
    #
    # @param relation [ActiveRecord::Relation<Event>]
    #
    # @return [ActiveRecord::Relation<Event>]
    def apply_username_filter(relation)
      username = params[:username].to_s.strip
      return relation if username.empty?

      relation.joins(:user).where("LOWER(users.username) = ?", username.downcase)
    end

    # Filters events by 2-letter country code (case-insensitive).
    #
    # @param relation [ActiveRecord::Relation<Event>]
    #
    # @return [ActiveRecord::Relation<Event>]
    def apply_country_code_filter(relation)
      country_code = params[:country_code].to_s.strip
      return relation if country_code.empty?

      relation.joins(:country).where("LOWER(countries.code) = ?", country_code.downcase)
    end

    # Applies optional +online+ and +cancelled+ boolean filters.
    #
    # @param relation [ActiveRecord::Relation<Event>]
    # @param online [Boolean, nil]
    # @param cancelled [Boolean, nil]
    #
    # @return [ActiveRecord::Relation<Event>]
    def apply_boolean_filters(relation, online:, cancelled:)
      relation = online ? relation.online : relation.not_online unless online.nil?
      relation = cancelled ? relation.nuligitaj : relation.not_cancelled unless cancelled.nil?
      relation
    end

    # Orders the relation deterministically by +date_start+ and +id+.
    #
    # @param relation [ActiveRecord::Relation<Event>]
    # @param order [String] +"asc"+ or +"desc"+
    #
    # @return [ActiveRecord::Relation<Event>]
    def apply_ordering(relation, order)
      direction = (order == "desc") ? :desc : :asc
      relation.order(date_start: direction, id: direction)
    end
  end
end
