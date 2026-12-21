# frozen_string_literal: true

require "test_helper"

class OrganizationsController::IndexTest < ActionDispatch::IntegrationTest
  test "should get index" do
    create(:organization)
    get organizations_url
    assert_response :success
  end

  test "does not issue per-organization count and blob queries" do
    organizations.each do |organization|
      organization.logo.attach(
        io: File.open(Rails.root.join("test/fixtures/files/logo.svg")),
        filename: "logo.svg",
        content_type: "image/svg+xml"
      )
    end

    assert_operator Organization.count, :>=, 2, "Expected multiple organizations on the index page"

    member_count_queries = []
    event_count_queries = []
    blob_queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if payload[:name] == "SCHEMA"

      sql = payload[:sql]
      member_count_queries << sql if sql.include?('"organization_users"') && sql.include?("COUNT(*)")
      event_count_queries << sql if sql.include?('"organization_events"') && sql.include?("COUNT(*)")
      blob_queries << sql if sql.include?('"active_storage_blobs"') && sql.include?('WHERE "active_storage_blobs"."id"')
    end

    begin
      get organizations_url
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_response :success
    assert_operator member_count_queries.size, :<=, 1,
      "Expected at most 1 member COUNT query, got #{member_count_queries.size}:\n#{member_count_queries.join("\n")}"
    assert_operator event_count_queries.size, :<=, 1,
      "Expected at most 1 event COUNT query, got #{event_count_queries.size}:\n#{event_count_queries.join("\n")}"
    assert_operator blob_queries.size, :<=, 1,
      "Expected at most 1 active_storage_blobs lookup query, got #{blob_queries.size}:\n#{blob_queries.join("\n")}"
  end

  test "renders batched member and event counts for each organization" do
    organization = organizations(:rotterdam_centre)
    organization.events << events(:valid_event)

    get organizations_url

    assert_response :success
    assert_select "a[href=?]", organization_url(short_name: organization.short_name) do |elements|
      counts = elements.first.css("div.tw\\:col-span-2.tw\\:lg\\:col-span-1.tw\\:text-center").map { |el| el.text.strip }
      assert_equal ["1", "2"], counts
    end
  end
end
