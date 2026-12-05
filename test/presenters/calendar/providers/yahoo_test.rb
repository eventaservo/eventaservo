# frozen_string_literal: true

require "test_helper"

class Calendar::Providers::YahooTest < ActiveSupport::TestCase
  def setup
    @event = events(:valid_event)
    @provider = :yahoo
  end

  test "returns a valid Yahoo Calendar URL" do
    url = Calendar::Providers::Yahoo.new(event: @event, provider: @provider).url
    assert_includes url, "https://calendar.yahoo.com/?"
    assert_includes url, "title=Rails+Conference+2024"
  end

  test "encodes query parameters without invoking URI::Generic#query=" do
    @event.title = "Esperanto ĉĝĥĵŝŭ & 100%"
    @event.description = "Priskribo kun ĉapelitaj literoj & simboloj + spacoj"

    url = begin
      URI::Generic.define_method(:__original_query_eq_for_test__, URI::Generic.instance_method(:query=))
      URI::Generic.define_method(:query=) { |_value| raise Regexp::TimeoutError, "regexp match timeout" }
      Calendar::Providers::Yahoo.new(event: @event, provider: @provider).url
    ensure
      if URI::Generic.method_defined?(:__original_query_eq_for_test__)
        URI::Generic.define_method(:query=, URI::Generic.instance_method(:__original_query_eq_for_test__))
        URI::Generic.remove_method(:__original_query_eq_for_test__)
      end
    end

    parsed = URI.parse(url)
    params = URI.decode_www_form(parsed.query).to_h

    assert_equal "https", parsed.scheme
    assert_equal "calendar.yahoo.com", parsed.host
    assert_equal "/", parsed.path
    assert_equal @event.title, params["title"]
    assert_includes params["desc"], @event.description
  end
end
