# frozen_string_literal: true

module Api
  module V3
    # RESTful English JSON controller for reading and managing events via API v3.
    #
    # Supports listing all non-deleted events with composable filters, reading
    # any non-deleted event by UUID, and creating, updating, cancelling,
    # uncancelling, and soft-deleting events subject to {EventPolicy}.
    class EventsController < ApiController
      UUID_REGEX = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
      FILTER_PARAMS = %i[
        manageable date_from date_to month status
        organization username country_code online cancelled order
      ].freeze
      PERMITTED_FIELDS = %i[
        title description content date_start date_end time_zone
        site email short_url international_calendar
        online address city country_code
      ].freeze

      before_action :set_event, only: %i[show update cancel uncancel destroy]
      before_action :authorize_event!, only: %i[update cancel uncancel destroy]

      # Lists non-deleted events across the system with composable filters.
      #
      # @return [void]
      def index
        result = ::Events::ApiListQuery.new(user: @user, params: filter_params).call
        unless result.valid?
          render_validation_error(result.errors) and return
        end

        ahoy.track "API V3 List Events", kind: "api"
        @pagy, @events = pagy(result.relation, limit: per_page_limit)
        ActionText::AttachablePreloader.with_preloaded(@events.filter_map(&:rich_text_enhavo)) do
          render :index
        end
      end

      # Returns a single non-deleted event by UUID.
      #
      # @return [void]
      def show
        ahoy.track "API V3 Show Event", kind: "api", event_uuid: @event.uuid
      end

      # Creates a new event owned by the authenticated user.
      #
      # @return [void]
      def create
        result = Api::V2::Events::Create.call(user: @user, params: event_payload)

        if result.success?
          @event = result.payload
          ahoy.track "API V3 Create Event", kind: "api", event_uuid: @event.uuid
          render :show, status: :created
        else
          render_validation_error(result.error)
        end
      end

      # Updates an existing event using strict PATCH semantics.
      #
      # @return [void]
      def update
        result = Api::V2::Events::Update.call(event: @event, user: @user, params: event_payload)

        if result.success?
          @event = result.payload
          ahoy.track "API V3 Update Event", kind: "api", event_uuid: @event.uuid
          render :show, status: :ok
        elsif result.error == :forbidden
          render_forbidden
        else
          render_validation_error(result.error)
        end
      end

      # Cancels an event with an optional reason.
      #
      # @return [void]
      def cancel
        result = ::Events::Cancel.call(event: @event, user: @user, cancel_reason: params[:cancel_reason])

        if result.success?
          @event = result.payload
          ahoy.track "API V3 Cancel Event", kind: "api", event_uuid: @event.uuid
          render :show, status: :ok
        else
          render_validation_error(result.error)
        end
      end

      # Uncancels a previously cancelled event and clears its cancellation reason.
      #
      # @return [void]
      def uncancel
        result = ::Events::Uncancel.call(event: @event, user: @user)

        if result.success?
          @event = result.payload
          ahoy.track "API V3 Uncancel Event", kind: "api", event_uuid: @event.uuid
          render :show, status: :ok
        else
          render_validation_error(result.error)
        end
      end

      # Soft-deletes an event via {Events::SoftDelete}.
      #
      # @return [void]
      def destroy
        result = ::Events::SoftDelete.call(event: @event, user: @user)

        if result.success?
          ahoy.track "API V3 Delete Event", kind: "api", event_uuid: @event.uuid
          head :no_content
        else
          render json: {error: result.error}, status: :unprocessable_entity
        end
      end

      private

      # Extracts allowed query string filter parameters for {#index}.
      #
      # @return [Hash]
      def filter_params
        params.permit(*FILTER_PARAMS).to_h
      end

      # Loads the requested non-deleted event by UUID or renders 404.
      #
      # @return [void]
      def set_event
        uuid = params[:uuid].to_s
        @event = if uuid.match?(UUID_REGEX)
          Event.includes(:country, :user, :organizations, :tags, :rich_text_enhavo).find_by(uuid:)
        end

        render json: {error: "Event not found"}, status: :not_found if @event.nil?
      end

      # Ensures the authenticated user is authorized to mutate the target event.
      #
      # @return [void]
      def authorize_event!
        render_forbidden unless EventPolicy.new(user: @user, event: @event).edit?
      end

      # Extracts permitted event attributes from either top-level or nested +event+ params.
      #
      # @return [Hash]
      def event_payload
        source = params[:event].is_a?(ActionController::Parameters) ? params[:event] : params
        raw = source.to_unsafe_h.symbolize_keys

        payload = {}
        PERMITTED_FIELDS.each do |field|
          payload[field] = raw[field] if raw.key?(field)
        end

        payload[:organization_short_names] = raw[:organization_short_names] if raw.key?(:organization_short_names)
        payload[:tags] = raw[:tags] if raw.key?(:tags)
        payload
      end
    end
  end
end
