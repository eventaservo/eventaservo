# frozen_string_literal: true

require "application_system_test_case"

# End-to-end browser tests for the Leaflet map view and MarkerClusterGroup v2 clustering.
class MapViewSystemTest < ApplicationSystemTestCase
  test "renders styled marker cluster for nearby events and reveals markers on click" do
    country = countries(:afghanistan)
    first_event = events(:valid_event)
    second_event = events(:esperanto_meetup)

    # Co-locate both upcoming fixture events so they always cluster together on initial zoom
    second_event.update_columns(
      latitude: first_event.latitude,
      longitude: first_event.longitude,
      online: false
    )

    country_path = events_by_country_path(
      continent: country.continent.normalized,
      country_name: country.name.normalized
    )

    visit country_path
    page.driver.browser.manage.add_cookie(name: "vidmaniero", value: "mapo")
    visit country_path

    assert_selector "#map-view-container.leaflet-container"
    assert_selector ".marker-cluster", text: "2"

    cluster_styles = evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector(".marker-cluster")
        const style = getComputedStyle(el)
        return {
          borderRadius: style.borderRadius,
          backgroundColor: style.backgroundColor
        }
      })()
    JS

    assert_equal "20px", cluster_styles["borderRadius"]
    refute_equal "rgba(0, 0, 0, 0)", cluster_styles["backgroundColor"]

    find(".marker-cluster").click

    assert_selector "img.leaflet-marker-icon", count: 2
  end
end
