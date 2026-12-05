# frozen_string_literal: true

require "test_helper"

class Calendar::Providers::OutlookTest < ActiveSupport::TestCase
  def setup
    @event = events(:valid_event)
    @provider = :outlook
  end

  test "returns a valid Outlook Calendar URL" do
    url = Calendar::Providers::Outlook.new(event: @event, provider: @provider).url
    assert_includes url, "https://outlook.live.com/calendar/0/deeplink/compose?"
    assert_includes url, "subject=Rails+Conference+2024"
  end

  test "encodes query parameters without invoking URI::Generic#query=" do
    @event.title = "Esperanto ĉĝĥĵŝŭ & 100%"
    @event.description = "Priskribo kun ĉapelitaj literoj & simboloj + spacoj"

    url = begin
      URI::Generic.define_method(:__original_query_eq_for_test__, URI::Generic.instance_method(:query=))
      URI::Generic.define_method(:query=) { |_value| raise Regexp::TimeoutError, "regexp match timeout" }
      Calendar::Providers::Outlook.new(event: @event, provider: @provider).url
    ensure
      if URI::Generic.method_defined?(:__original_query_eq_for_test__)
        URI::Generic.define_method(:query=, URI::Generic.instance_method(:__original_query_eq_for_test__))
        URI::Generic.remove_method(:__original_query_eq_for_test__)
      end
    end

    parsed = URI.parse(url)
    params = URI.decode_www_form(parsed.query).to_h

    assert_equal "https", parsed.scheme
    assert_equal "outlook.live.com", parsed.host
    assert_equal "/calendar/0/deeplink/compose", parsed.path
    assert_equal @event.title, params["subject"]
    assert_includes params["body"], @event.description
  end
end
