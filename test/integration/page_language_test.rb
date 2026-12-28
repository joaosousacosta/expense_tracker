require "test_helper"

class PageLanguageTest < ActionDispatch::IntegrationTest
  test "the pages say they are in English, signed in or not" do
    get new_session_path
    assert_select "html[lang=en]"

    sign_in_as users(:one)
    get root_path
    assert_response :success
    assert_select "html[lang=en]"
  end

  test "the emails say they are in English" do
    email = PasswordsMailer.reset(users(:one))

    assert_equal "en", Nokogiri::HTML5(email.html_part.decoded).at_css("html")["lang"]
  end
end
