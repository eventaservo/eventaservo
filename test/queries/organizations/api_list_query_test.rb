# frozen_string_literal: true

require "test_helper"

class Organizations::ApiListQueryTest < ActiveSupport::TestCase
  test "returns all organizations ordered by name ascending" do
    result = Organizations::ApiListQuery.new.call.to_a

    assert_equal Organization.count, result.size
    assert_equal result.map(&:name).sort, result.map(&:name)
  end

  test "filters organizations by country_code case-insensitively" do
    organizations(:ilei).update!(country: countries(:france))
    organizations(:sat).update!(country: countries(:france))
    organizations(:rotterdam_centre).update!(country: countries(:brazil))

    result = Organizations::ApiListQuery.new(country_code: "FR").call.to_a

    assert_includes result, organizations(:ilei)
    assert_includes result, organizations(:sat)
    assert_not_includes result, organizations(:rotterdam_centre)
  end

  test "returns empty relation for unknown country_code" do
    result = Organizations::ApiListQuery.new(country_code: "zz").call

    assert_empty result
  end
end
