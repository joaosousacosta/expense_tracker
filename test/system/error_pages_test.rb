require "application_system_test_case"

class ErrorPagesTest < ApplicationSystemTestCase
  test "the missing page leads back to a dashboard that works, also when Turbo opened it" do
    sign_in_through_form(users(:one))

    visit "/no-such-page"
    assert_back_to_a_working_dashboard

    mark_page
    execute_script("Turbo.visit('/no-such-page')")
    assert_selector "h1", text: "This page doesn't exist"
    assert page_not_reloaded?
    assert_back_to_a_working_dashboard
  end

  test "signed out, the missing page leads to signing in" do
    visit "/no-such-page"
    click_on "Go to the dashboard"

    assert_selector "h1", text: "Sign in"
  end

  private
    def assert_back_to_a_working_dashboard
      assert_selector "h1", text: "This page doesn't exist"
      click_on "Go to the dashboard"
      assert_selector "h1", text: "Dashboard"
      assert_selector "html[lang=en]"
      click_on "Quick entry"
      assert_selector "dialog[open]"
    end
end
