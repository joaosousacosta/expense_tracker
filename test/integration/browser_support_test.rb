require "test_helper"

class BrowserSupportTest < ActionDispatch::IntegrationTest
  test "browsers too old for the menu and the styles get the unsupported page" do
    { "Firefox 127" => [ firefox(127), :not_acceptable ], "Firefox 128" => [ firefox(128), :success ],
      "Chrome 119" => [ chrome(119), :not_acceptable ], "Chrome 120" => [ chrome(120), :success ] }.each do |name, (user_agent, status)|
      get new_session_path, headers: { "User-Agent" => user_agent }
      assert_response status, name
      assert_select "h1", { text: "Your browser is too old for this app", count: status == :success ? 0 : 1 }, name
    end
  end

  private
    def firefox(version) = "Mozilla/5.0 (X11; Linux x86_64; rv:#{version}.0) Gecko/20100101 Firefox/#{version}.0"
    def chrome(version) = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/#{version}.0.0.0 Safari/537.36"
end
