# frozen_string_literal: true

require "test_helper"

# Checks password reset error responses for Turbo requests.
class Users::PasswordsController::UpdateTest < ActionDispatch::IntegrationTest
  test "submitting an invalid reset password token returns 422 and renders error messages" do
    put user_password_path,
      params: {
        user: {
          reset_password_token: "invalid-token",
          password: "newpassword123",
          password_confirmation: "newpassword123"
        }
      },
      headers: {"Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"}

    assert_response :unprocessable_content
    assert_includes response.body, "error_explanation"
  end

  test "submitting mismatched passwords returns 422 and renders error messages" do
    user = users(:user)
    token = user.send_reset_password_instructions

    put user_password_path,
      params: {
        user: {
          reset_password_token: token,
          password: "newpassword123",
          password_confirmation: "different123"
        }
      },
      headers: {"Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml"}

    assert_response :unprocessable_content
    assert_includes response.body, "error_explanation"
  end
end
