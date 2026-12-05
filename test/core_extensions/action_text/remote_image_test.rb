# frozen_string_literal: true

require "test_helper"

class ActionText::Attachables::RemoteImageTest < ActiveSupport::TestCase
  test "accepts valid http, https, protocol-relative, root-relative, and data image URLs" do
    valid_urls = [
      "https://example.com/poster.png",
      "http://example.com/poster.jpg",
      "//example.com/poster.webp",
      "/uploads/poster.png",
      "data:image/png;base64,iVBORw0KGgo="
    ]

    valid_urls.each do |url|
      html = %(<action-text-attachment url="#{url}" content-type="image/png"></action-text-attachment>)
      content = ActionText::Content.new(html)

      assert_instance_of ActionText::Attachables::RemoteImage, content.attachables.first, "Expected #{url} to be a RemoteImage"
      assert_includes content.to_s, url
    end
  end

  test "falls back to missing attachable for blob and non-remote URLs without raising Propshaft errors" do
    invalid_urls = [
      "blob:https://eventaservo.org/c70b824e-9268-430e-bb05-853b19b6294d",
      "relative-image.png",
      "javascript:alert(1)",
      "file:///etc/passwd",
      " https://example.com/leading-space.png",
      ""
    ]

    invalid_urls.each do |url|
      html = %(<action-text-attachment url="#{url}" content-type="image/png"></action-text-attachment>)
      content = ActionText::Content.new(html)

      assert_instance_of ActionText::Attachables::MissingAttachable, content.attachables.first, "Expected #{url.inspect} to fall back to MissingAttachable"
      assert_nothing_raised { content.to_s }
    end
  end
end
