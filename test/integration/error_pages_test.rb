require "test_helper"

class ErrorPagesTest < ActionDispatch::IntegrationTest
  PAGES = %w[400 404 405 406 406-unsupported-browser 422 500].freeze

  test "an address that doesn't exist is a 404 with the app's page, signed in or not" do
    [ "signed out", "signed in" ].each do |state|
      sign_in_as users(:one) if state == "signed in"

      [ "/no-such-page", "/no/such/page", "/entriess?month=2026-11", "/no-such-page.json" ].each do |path|
        get path
        assert_missing_page "#{state}, #{path}"
      end
      %i[post patch put delete].each do |verb|
        public_send(verb, "/no-such-page")
        assert_missing_page "#{state}, #{verb}"
      end
    end
  end

  test "an address that doesn't exist isn't kept as the place to return to after signing in" do
    get "/no-such-page"

    assert_nil session[:return_to_after_authenticating]
  end

  test "something that asks for JSON gets it" do
    get "/no-such-page", headers: { "Accept" => "application/json" }

    assert_response :not_found
    assert_equal({ "status" => 404, "error" => "Not Found" }, response.parsed_body)
  end

  test "without the technical details, a missing record and someone else's look the same" do
    sign_in_as users(:one)
    theirs = entries(:landlord)
    assert_not_equal users(:one), theirs.category.user

    without_error_details do
      [ entry_path(theirs), entry_path(Entry.maximum(:id) + 1) ].each do |path|
        get path
        assert_missing_page path
      end
    end
  end

  test "a format that a page doesn't have is a 406 with the app's page" do
    without_error_details do
      get "/session/new.pdf"
      assert_error_page :not_acceptable, "406"

      [ "application/pdf", "nonsense" ].each do |accept|
        get "/session/new", headers: { "Accept" => accept }
        assert_error_page :not_acceptable, "406", accept
      end

      sign_in_as users(:one)
      get "/entries.pdf"
      assert_error_page :not_acceptable, "406"
    end
  end

  test "an HTTP method that Rails doesn't know is a 405 with the app's page" do
    without_error_details do
      post new_session_path, params: { _method: "LINK" }
      assert_error_page :method_not_allowed, "405"
    end
  end

  test "a format that can describe the error still gets it" do
    without_error_details do
      get "/session/new.json"

      assert_response :not_acceptable
      assert_equal({ "status" => 406, "error" => "Not Acceptable" }, response.parsed_body)
    end
  end

  test "the pages load nothing but the icon, so they work with the database down" do
    PAGES.each do |name|
      html = page(name)
      assert_empty html.css("script, img, iframe"), name
      assert_equal [ "/icon.png" ], html.css("link").map { |link| link["href"] }, name
      assert_no_match(/url\(|@import|https?:/, html.at_css("style").text, name)
    end
  end

  test "the pages share one style, with the app's colours" do
    assert_equal 1, PAGES.map { |name| page(name).at_css("style").text }.uniq.size

    tokens = Rails.root.join("app/assets/tailwind/application.css").read.scan(/#\h{6}\b/)
    used = page("404").at_css("style").text.scan(/#\h+\b/)
    assert_not_empty used
    assert_empty used - tokens - [ "#FFFFFF" ]
  end

  test "every page says which error it is and only the unsupported browser has nowhere to go" do
    PAGES.each do |name|
      html = page(name)
      assert_equal html.at_css("h1").text, html.at_css("title").text, name
      assert_includes html.at_css("main").text, "Error #{name.to_i}", name
      assert_equal name == "406-unsupported-browser" ? [] : [ "/" ], html.css("a").map { |link| link["href"] }.uniq, name
    end
  end

  test "the health check still answers" do
    get rails_health_check_path

    assert_response :success
  end

  private
    def page(name) = Nokogiri::HTML5(Rails.public_path.join("#{name}.html").read)

    def assert_missing_page(message) = assert_error_page(:not_found, "404", message)

    def assert_error_page(status, name, message = nil)
      assert_response status, message
      assert_equal Rails.public_path.join("#{name}.html").read, response.body, message
    end

    # As in production, where Rails doesn't show its own error screen
    def without_error_details
      config = Rails.application.env_config
      before = config["action_dispatch.show_detailed_exceptions"]
      config["action_dispatch.show_detailed_exceptions"] = false
      yield
    ensure
      config["action_dispatch.show_detailed_exceptions"] = before
    end
end
