module EventServices
  class ScheduleReminders
    # @param [Event] event
    #
    def initialize(event)
      @event = event
    end

    #
    # Deletes all enqueued jobs for the event and creates new ones
    #
    # @return [Boolean]
    #
    def call
      delete_enqueued_jobs

      jobs = [
        build_reminder_job(2.hours, "2.hours"),
        build_reminder_job(1.week, "1.week"),
        build_reminder_job(1.month, "1.month")
      ].compact

      ActiveJob.perform_all_later(jobs) if jobs.any?

      update_event_reminder_job_ids(jobs.map(&:job_id))
    rescue => e
      Sentry.capture_exception(e)
    end

    #
    # Delete all enqued jobs for the event, based on the event's metadata["event_reminder_job_ids"]
    #
    # @return [Boolean]
    #
    def delete_enqueued_jobs
      return if @event.event_reminder_job_ids.blank?

      @event.event_reminder_job_ids.each do |job_id|
        next unless job_id.is_a?(String)

        SolidQueue::Job.find_by(active_job_id: job_id)&.destroy
      end
    rescue
      Rails.logger.warn("Failed to delete enqueued jobs for event ##{@event.id}")
    ensure
      update_event_reminder_job_ids([])
    end

    private

    #
    # Updates the event's metadata["event_reminder_job_ids"] with the new value
    #
    # @param [String] new_value
    #
    # @return [Boolean] True if the update was successful, false otherwise
    #
    def update_event_reminder_job_ids(new_value)
      new_event_metadata = @event.metadata
      new_event_metadata["event_reminder_job_ids"] = new_value
      @event.update_column(:metadata, new_event_metadata)
    end

    #
    # Builds a new ActiveJob job to send a reminder to the event's participants.
    #
    # @param reminder_date [ActiveSupport::Duration] Time before the event starts
    # @param reminder_date_string [String] String representation of the reminder date
    #
    # @return [SciigasUzantojnAntauEventoJob | nil] the configured job (nil when the reminder date has passed)
    #
    def build_reminder_job(reminder_date, reminder_date_string)
      return unless @event.date_start > (DateTime.now + reminder_date)

      SciigasUzantojnAntauEventoJob
        .new(@event.id, reminder_date_string)
        .set(wait_until: @event.date_start - reminder_date)
    end
  end
end
