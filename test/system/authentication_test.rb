require "application_system_test_case"

class AuthenticationTest < ApplicationSystemTestCase
  test "signing up sets up two-factor, then signing back in asks for a code" do
    visit new_registration_url
    fill_in "Email address", with: "brand-new@example.com"
    fill_in "Password", with: "a-long-passphrase"
    fill_in "Confirm password", with: "a-long-passphrase"
    click_on "Create account"

    set_up_two_factor
    assert_selector "h1", text: "Dashboard"
    assert_text "brand-new@example.com"

    click_on "Sign out"
    assert_selector "h1", text: "Sign in"

    sign_in_through_form(User.find_by!(email_address: "brand-new@example.com"), password: "a-long-passphrase")
    assert_selector "h1", text: "Dashboard"
  end

  test "a wrong authentication code keeps the user out" do
    visit new_session_url
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: FIXTURE_PASSWORD
    click_on "Sign in"

    fill_in "Authentication code", with: "000000"
    click_on "Verify"
    assert_text "That code didn't work"
    assert_no_selector "h1", text: "Dashboard"
  end

  test "wrong password keeps the user on the sign in page" do
    visit new_session_url
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "wrong-password"
    click_on "Sign in"

    assert_text "Try another email address or password."
  end

  test "password rules give live feedback while typing" do
    visit new_registration_url
    fill_in "Email address", with: "maria@example.com"

    fill_in "Password", with: "maria-short"
    assert_selector "li.text-ink-400[data-rule=length]"
    assert_selector "li.text-ink-400[data-rule=email]"

    fill_in "Password", with: "correct-horse-battery"
    fill_in "Confirm password", with: "correct-horse-battery"
    assert_selector "li.text-good-700[data-rule=length]"
    assert_selector "li.text-good-700[data-rule=email]"
    assert_selector "li.text-good-700[data-rule=match]"
  end

  test "a common password is rejected by the server" do
    visit new_registration_url
    fill_in "Email address", with: "maria@example.com"
    fill_in "Password", with: "password1234"
    fill_in "Confirm password", with: "password1234"
    click_on "Create account"

    assert_text "Password is too common"
  end

  test "going back after signing out doesn't show private pages" do
    user = users(:one)
    sign_in_through_form(user)
    click_on "Security"
    assert_selector "h1", text: "Recovery codes"
    user.update_column(:otp_last_used_at, nil)
    fill_in "Authentication code", with: ROTP::TOTP.new(user.otp_secret).now
    click_on "Generate new codes"
    assert_selector "li.recovery-code", count: User::RECOVERY_CODE_COUNT

    click_on "Sign out"
    assert_selector "h1", text: "Sign in"

    # The codes, and then the dashboard, which came with a full page load
    2.times do
      go_back_and_wait
      assert_selector "h1", text: "Sign in"
      assert_no_button "Sign out"
    end
  end

  test "going back after signing out doesn't bring back the typed password" do
    sign_in_through_form(users(:one))
    click_on "Sign out"
    assert_selector "h1", text: "Sign in"

    # The dashboard, the code and the form that was sent
    3.times do
      go_back_and_wait
      assert_selector "h1", text: "Sign in"
      assert_field "Password", with: ""
    end
  end

  test "going back after signing in stays on the dashboard" do
    sign_in_through_form(users(:one))

    2.times do
      go_back_and_wait
      assert_selector "h1", text: "Dashboard"
      assert_no_selector "#alert"
    end
  end

  test "replacing the authenticator app" do
    user = users(:one)
    sign_in_through_form(user)
    click_on "Security"
    click_on "Replace authenticator app"

    user.update_column(:otp_last_used_at, nil)
    fill_in "Password", with: FIXTURE_PASSWORD
    fill_in "Current code", with: ROTP::TOTP.new(user.otp_secret).now
    # A second submit would carry the old cookie and end up signed out
    second_submit_blocked = evaluate_script(<<~JS)
      (() => {
        const form = document.querySelector("form[action='/two_factor/replacement']")
        form.requestSubmit()
        return !form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }))
      })()
    JS
    assert second_submit_blocked

    assert_selector "h1", text: "Scan with your new app"
    secret = find("#otp_secret").text.delete(" ")
    fill_in "Code from the new app", with: ROTP::TOTP.new(secret).now
    click_on "Replace app"
    assert_selector "li.recovery-code", count: User::RECOVERY_CODE_COUNT
    click_on "I've saved them, continue"
    assert_selector "h1", text: "Dashboard"

    click_on "Sign out"
    assert_selector "h1", text: "Sign in"
    sign_in_through_form(user.reload)
    assert_selector "h1", text: "Dashboard"
  end

  private
    # Back can lead to the same address, so only a mark on the page tells that it was left
    def go_back_and_wait
      execute_script("document.documentElement.dataset.left = true")
      go_back
      assert_no_selector "html[data-left]"
    end
end
