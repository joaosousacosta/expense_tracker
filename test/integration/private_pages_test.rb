require "test_helper"

class PrivatePagesTest < ActionDispatch::IntegrationTest
  test "the browser is told not to keep the pages of a signed-in user" do
    sign_in_as users(:one)

    [ root_url, entries_url, entry_url(entries(:groceries)), entries_url(format: :csv), insights_url, categories_url,
      recurring_entries_url, savings_goals_url, categorization_rules_url, imports_url, recovery_codes_url ].each do |url|
      get url
      assert_response :success, url
      assert_not_kept url
    end
  end

  test "nor their refused forms, frames and streams" do
    sign_in_as users(:one)

    post categories_url, params: { category: { name: "" } }
    assert_response :unprocessable_content
    assert_not_kept "refused form"

    get edit_entry_url(entries(:groceries)), headers: { "Turbo-Frame" => "entry" }
    assert_not_kept "frame"

    post quick_entry_url, params: { entry: { amount: "" } }, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_not_kept "stream"
  end

  # Back would bring the typed password, and Turbo can load private pages into a page that was kept
  test "nor the pages from before signing in" do
    [ new_session_url, new_registration_url, new_password_url, edit_password_url(token: users(:one).password_reset_token),
      sign_in_link_url(token: users(:one).generate_token_for(:email_sign_in)) ].each do |url|
      get url
      assert_response :success, url
      assert_not_kept url
    end

    post session_url, params: { email_address: users(:one).email_address, password: FIXTURE_PASSWORD }
    follow_redirect!
    assert_select "h1", "Enter your code"
    assert_not_kept "challenge"
  end

  test "going back to the code after signing in leads to the dashboard, without an error" do
    sign_in_as users(:one)

    [ new_two_factor_challenge_url, new_two_factor_setup_url ].each do |url|
      get url
      assert_redirected_to root_url
      assert_nil flash[:alert]
    end
  end

  private
    def assert_not_kept(what) = assert_equal("no-store", response.headers["Cache-Control"], what)
end
