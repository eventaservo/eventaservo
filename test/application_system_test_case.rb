# frozen_string_literal: true

require "test_helper"

# Chrome 158+ rejects `origin: "*"` in CDP `Storage.clearDataForOrigin` called by
# Capybara 3.40's ChromeDriver#reset!. Clear storage on the active origin before
# navigating to about:blank and fall back to clearing cookies when Chrome rejects
# the wildcard origin.
module CapybaraChromeWildcardOriginResetPatch
  # @return [void]
  def reset!
    clear_storage if @browser
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => e
    raise unless e.message.include?("* is not a valid URL")

    delete_all_cookies
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeWildcardOriginResetPatch)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  Capybara.register_driver :remote_chrome do |app|
    chrome_options = Selenium::WebDriver::Chrome::Options.new
    chrome_options.args << "--no-sandbox"
    chrome_options.args << "--disable-gpu"
    chrome_options.args << "--window-size=530,1170"
    chrome_options.args << "--disable-dev-shm-usage"

    Capybara::Selenium::Driver.new(
      app,
      browser: :remote,
      url: "http://eventaservo-selenium:4444/wd/hub",
      capabilities: chrome_options
    )
  end

  if ENV["CI"].present?
    driven_by :selenium, using: :headless_chrome, screen_size: [540, 1170]
  elsif ENV["SELENIUM_REMOTE"].present?
    driven_by :remote_chrome
    Capybara.server_host = "0.0.0.0"
    Capybara.server_port = 3001
    Capybara.app_host = "http://backend:3001"
  else
    driven_by :selenium, using: :headless_chrome, screen_size: [540, 1170]
  end

  def login_as(user = nil)
    user ||= create(:user, :e2e_test_user)
    visit new_user_session_path
    fill_in "user_email", with: user.email
    fill_in "user_password", with: "administranto" # Assuming this is the password for the factory user
    click_on "Ensaluti"

    retries = 0
    begin
      assert_text "Sukcesa ensaluto"
    rescue Selenium::WebDriver::Error::UnknownError => e
      raise unless e.message.include?("Node with given id does not belong to the document") && (retries += 1) <= 5

      sleep 0.1
      retry
    end
  end
end
