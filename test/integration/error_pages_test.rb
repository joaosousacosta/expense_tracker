require "test_helper"

class ErrorPagesTest < ActionDispatch::IntegrationTest
  PAGES = %w[400 404 406-unsupported-browser 422 500].freeze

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
      assert_equal name.start_with?("406") ? [] : [ "/" ], html.css("a").map { |link| link["href"] }.uniq, name
    end
  end

  test "the health check still answers" do
    get rails_health_check_path

    assert_response :success
  end

  private
    def page(name) = Nokogiri::HTML5(Rails.public_path.join("#{name}.html").read)

    def assert_missing_page(message)
      assert_response :not_found, message
      assert_equal Rails.public_path.join("404.html").read, response.body, message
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
