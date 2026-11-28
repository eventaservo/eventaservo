# frozen_string_literal: true

require "test_helper"

class Events::ApiListQueryTest < ActiveSupport::TestCase
  setup do
    @user = users(:speaker)
    @owner = users(:user)
  end

  test "returns all non-deleted events ordered by date_start ascending by default" do
    deleted_event = events(:valid_event).dup
    deleted_event.assign_attributes(code: "del123", deleted: true)
    deleted_event.save!

    result = Events::ApiListQuery.new(user: @user).call

    assert result.valid?
    events_list = result.relation.to_a
    assert_includes events_list, events(:valid_event)
    assert_includes events_list, events(:past_event_danio_older)
    assert_not_includes events_list, deleted_event
    assert_equal events_list.map(&:date_start).sort, events_list.map(&:date_start)
  end

  test "orders by date_start descending when order is desc" do
    result = Events::ApiListQuery.new(user: @user, params: {order: "desc"}).call

    assert result.valid?
    dates = result.relation.map(&:date_start)
    assert_equal dates.sort.reverse, dates
  end

  test "restricts to manageable events when manageable is true" do
    own_event = events(:valid_event).dup
    own_event.assign_attributes(title: "Speaker Own Event", code: "spk001", user: @user)
    own_event.save!

    manageable_result = Events::ApiListQuery.new(user: @user, params: {manageable: "true"}).call
    all_result = Events::ApiListQuery.new(user: @user, params: {manageable: "false"}).call

    assert manageable_result.valid?
    assert_includes manageable_result.relation, own_event
    assert_not_includes manageable_result.relation, events(:valid_event)

    assert all_result.valid?
    assert_includes all_result.relation, own_event
    assert_includes all_result.relation, events(:valid_event)
  end

  test "filters by status upcoming and past" do
    upcoming = Events::ApiListQuery.new(user: @user, params: {status: "upcoming"}).call
    past = Events::ApiListQuery.new(user: @user, params: {status: "past"}).call

    assert upcoming.valid?
    assert_includes upcoming.relation, events(:valid_event)
    assert_not_includes upcoming.relation, events(:past_event_danio_older)

    assert past.valid?
    assert_includes past.relation, events(:past_event_danio_older)
    assert_not_includes past.relation, events(:valid_event)
  end

  test "filters by date_from and date_to with overlap semantics" do
    spanning_event = events(:valid_event).dup
    spanning_event.assign_attributes(
      title: "Cross Month Congress",
      code: "span001",
      date_start: Time.utc(2027, 4, 29, 10, 0),
      date_end: Time.utc(2027, 5, 3, 18, 0)
    )
    spanning_event.save!

    outside_event = events(:valid_event).dup
    outside_event.assign_attributes(
      title: "June Event",
      code: "june001",
      date_start: Time.utc(2027, 6, 5, 10, 0),
      date_end: Time.utc(2027, 6, 6, 18, 0)
    )
    outside_event.save!

    result = Events::ApiListQuery.new(
      user: @user,
      params: {date_from: "2027-05-01", date_to: "2027-05-31"}
    ).call

    assert result.valid?
    assert_includes result.relation, spanning_event
    assert_not_includes result.relation, outside_event
  end

  test "supports open date ranges with only date_from or only date_to" do
    early_event = events(:valid_event).dup
    early_event.assign_attributes(
      title: "Year 2020 Event",
      code: "y2020",
      date_start: Time.utc(2020, 3, 10, 10, 0),
      date_end: Time.utc(2020, 3, 11, 18, 0)
    )
    early_event.save!

    future_event = events(:valid_event).dup
    future_event.assign_attributes(
      title: "Year 2030 Event",
      code: "y2030",
      date_start: Time.utc(2030, 8, 10, 10, 0),
      date_end: Time.utc(2030, 8, 11, 18, 0)
    )
    future_event.save!

    from_only = Events::ApiListQuery.new(user: @user, params: {date_from: "2030-01-01"}).call
    to_only = Events::ApiListQuery.new(user: @user, params: {date_to: "2020-12-31"}).call

    assert from_only.valid?
    assert_includes from_only.relation, future_event
    assert_not_includes from_only.relation, early_event

    assert to_only.valid?
    assert_includes to_only.relation, early_event
    assert_not_includes to_only.relation, future_event
  end

  test "filters by month with overlap semantics" do
    may_event = events(:valid_event).dup
    may_event.assign_attributes(
      title: "May Spanning Event",
      code: "may001",
      date_start: Time.utc(2028, 4, 30, 12, 0),
      date_end: Time.utc(2028, 5, 2, 12, 0)
    )
    may_event.save!

    result = Events::ApiListQuery.new(user: @user, params: {month: "2028-05"}).call

    assert result.valid?
    assert_includes result.relation, may_event
    assert_not_includes result.relation, events(:past_event_danio_older)
  end

  test "filters by single or multiple comma-separated organizations case-insensitively without duplicates or trimming associations" do
    event = events(:valid_event).dup
    event.assign_attributes(title: "Organization Filter Event", code: "org001", uuid: SecureRandom.uuid)
    event.save!
    event.organizations << organizations(:ilei)
    event.organizations << organizations(:sat)

    multi_result = Events::ApiListQuery.new(user: @user, params: {organization: "ilei, SAT"}).call
    assert multi_result.valid?
    assert_equal [event.id], multi_result.relation.map(&:id)

    single_result = Events::ApiListQuery.new(user: @user, params: {organization: "ilei"}).call
    assert single_result.valid?
    loaded_event = single_result.relation.find { |record| record.id == event.id }
    assert_not_nil loaded_event
    assert_equal %w[ILEI SAT], loaded_event.organizations.map(&:short_name).sort
  end

  test "filters by username case-insensitively" do
    speaker_event = events(:valid_event).dup
    speaker_event.assign_attributes(title: "Speaker Event", code: "spk002", user: @user)
    speaker_event.save!

    result = Events::ApiListQuery.new(user: @owner, params: {username: "SPEAKER_USER"}).call

    assert result.valid?
    assert_includes result.relation, speaker_event
    assert_not_includes result.relation, events(:valid_event)
  end

  test "filters by country_code case-insensitively" do
    result = Events::ApiListQuery.new(user: @user, params: {country_code: "AF"}).call

    assert result.valid?
    assert_includes result.relation, events(:valid_event)
    assert_not_includes result.relation, events(:past_event_danio_recent)
  end

  test "filters by online and cancelled flags" do
    online_cancelled = events(:valid_event).dup
    online_cancelled.assign_attributes(
      title: "Cancelled Online Event",
      code: "oncan1",
      online: true,
      cancelled: true
    )
    online_cancelled.save!

    online_only = Events::ApiListQuery.new(user: @user, params: {online: "true"}).call
    not_cancelled = Events::ApiListQuery.new(user: @user, params: {cancelled: "false"}).call
    cancelled_only = Events::ApiListQuery.new(user: @user, params: {cancelled: "true"}).call

    assert online_only.valid?
    assert_includes online_only.relation, online_cancelled
    assert_not_includes online_only.relation, events(:valid_event)

    assert not_cancelled.valid?
    assert_includes not_cancelled.relation, events(:valid_event)
    assert_not_includes not_cancelled.relation, online_cancelled

    assert cancelled_only.valid?
    assert_includes cancelled_only.relation, online_cancelled
    assert_not_includes cancelled_only.relation, events(:valid_event)
  end

  test "returns validation errors for invalid structural parameters" do
    result = Events::ApiListQuery.new(
      user: @user,
      params: {
        manageable: "maybe",
        online: "yes",
        cancelled: "nope",
        status: "invalid",
        order: "sideways",
        date_from: "2026-99-99",
        date_to: "not-a-date"
      }
    ).call

    assert_not result.valid?
    assert result.errors[:manageable].any?
    assert result.errors[:online].any?
    assert result.errors[:cancelled].any?
    assert result.errors[:status].any?
    assert result.errors[:order].any?
    assert result.errors[:date_from].any?
    assert result.errors[:date_to].any?
  end

  test "returns validation error when month is combined with date_from or date_to" do
    result = Events::ApiListQuery.new(
      user: @user,
      params: {month: "2026-05", date_from: "2026-05-01"}
    ).call

    assert_not result.valid?
    assert_includes result.errors[:month], "cannot be combined with date_from or date_to"
  end

  test "returns validation error when month is invalid or date_from is after date_to" do
    invalid_month = Events::ApiListQuery.new(user: @user, params: {month: "2026-13"}).call
    inverted_range = Events::ApiListQuery.new(
      user: @user,
      params: {date_from: "2026-06-10", date_to: "2026-06-01"}
    ).call

    assert_not invalid_month.valid?
    assert invalid_month.errors[:month].any?

    assert_not inverted_range.valid?
    assert_includes inverted_range.errors[:date_to], "must be on or after date_from"
  end
end
