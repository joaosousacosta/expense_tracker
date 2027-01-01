require "application_system_test_case"

class PhoneMenuTest < ApplicationSystemTestCase
  LINKS = %w[Dashboard Entries Recurring Goals Categories Rules Import Security]

  setup { sign_in_through_form(users(:one)) }
  # The browser is shared with the tests that run after this one
  teardown do
    page.driver.browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: false)
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "the menu holds every link, the account and the way out" do
    resize_to 360
    visit entries_url
    assert_no_link "Goals"
    assert_no_button "Sign out"

    click_on "Menu"
    within("#main_menu") do
      LINKS.each { |label| assert_link label, exact: true }
      assert_selector "a[aria-current=page]", count: 1, text: "Entries"
      assert_text users(:one).email_address
      click_on "Sign out"
    end
    assert_selector "h1", text: "Sign in"
  end

  test "it opens and closes from the keyboard and says whether it is open" do
    resize_to 360
    visit entries_url
    assert_equal false, announced_as_expanded?

    find_button("Menu").send_keys(:enter)
    assert_link "Goals"
    assert_equal true, announced_as_expanded?

    press :tab
    assert_equal "Dashboard", evaluate_script("document.activeElement.textContent")
    press :escape
    assert_no_link "Goals"
    assert_equal "Menu", evaluate_script("document.activeElement.textContent.trim()")
    assert_equal false, announced_as_expanded?
  end

  test "leaving it with the keyboard closes it, so it doesn't cover the page" do
    resize_to 360
    visit entries_url
    find_button("Menu").send_keys(:enter)
    find_button("Sign out").send_keys(:tab)
    assert_no_link "Goals"
    assert evaluate_script("document.querySelector('main').contains(document.activeElement)"), "the focus didn't move on to the page"
  end

  test "the button stays on the screen with very large text" do
    resize_to 360
    visit entries_url
    execute_script("document.documentElement.style.fontSize = '32px'")
    button = find_button("Menu").rect
    assert_operator button.x + button.width, :<=, evaluate_script("document.documentElement.clientWidth")
  end

  test "it is closed on the next page and on the copy Turbo keeps" do
    resize_to 360
    visit entries_url
    mark_page
    click_on "Menu"
    click_on "Goals"
    assert_selector "h1", text: "Savings goals"
    assert_no_link "Recurring"

    # Records the menu in every page Turbo shows, the cached copy included
    execute_script(<<~JS)
      window.shown = []
      addEventListener("turbo:render", () => shown.push([ document.documentElement.hasAttribute("data-turbo-preview"), document.querySelector("#main_menu").checkVisibility() ]))
    JS
    click_on "Menu"
    click_on "Entries"
    assert_selector "h1", text: "Entries"
    assert_no_selector "html[data-turbo-preview]"
    assert_no_link "Recurring"
    assert_includes evaluate_script("shown"), [ true, false ]
    assert_not_includes evaluate_script("shown").map(&:last), true
    assert page_not_reloaded?
  end

  test "it opens without JavaScript" do
    resize_to 360
    page.driver.browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: true)
    visit entries_url
    click_on "Menu"
    click_on "Goals"
    assert_selector "h1", text: "Savings goals"
    assert_no_link "Recurring"
  end

  test "a phone on its side can scroll to the way out" do
    resize_to 740, height: 340
    visit entries_url
    click_on "Menu"
    menu = find("#main_menu")
    assert_operator menu.rect.y + menu.rect.height, :<=, 340
    menu.scroll_to(:bottom)
    button = find_button("Sign out").rect
    assert_operator button.y + button.height, :<=, 340
  end

  test "widening the window with the menu open gives the full bar" do
    users(:one).reload.update!(email_address: "#{"longmailbox" * 5}@example.com")
    [ 1280, 1600 ].each do |width|
      resize_to 1100
      visit entries_url
      scroll_to 0, 100
      click_on "Menu"
      resize_to width
      assert_no_button "Menu"
      opened = bar_positions
      visit entries_url
      opened.zip(bar_positions).each { |open, closed| assert_in_delta closed, open, 2, "the bar moves at #{width}px" }
    end
  end

  test "a long email address fits in the menu and in the full bar" do
    users(:one).reload.update!(email_address: "#{"longmailbox" * 5}@example.com")
    [ 360, 1279 ].each do |width|
      resize_to width
      visit entries_url
      click_on "Menu"
      assert_button "Sign out"
      assert evaluate_script("(menu => menu.scrollWidth <= menu.clientWidth)(document.querySelector('#main_menu'))"), "the menu scrolls sideways at #{width}px"
    end

    resize_to 1280
    visit entries_url
    assert_no_button "Menu"
    LINKS.each { |label| assert_selector "nav a", exact_text: label }
    bar, out = find("nav > div").rect, find_button("Sign out").rect
    assert_operator out.x + out.width, :<=, bar.x + bar.width
    email = find("#current_user_email")
    assert_equal "ellipsis", email.style("text-overflow")["text-overflow"]
    assert email.evaluate_script("this.scrollWidth > this.clientWidth"), "the email isn't cut"
    assert_selector "#current_user_email[title='#{users(:one).email_address}']"

    [ 1280, 1400, 1536 ].each do |width|
      resize_to width
      brand, first_link = find("nav span", exact_text: "Expense Tracker").rect, find("nav a", exact_text: "Dashboard").rect
      assert_operator first_link.x - (brand.x + brand.width), :>=, 20, "the name touches the menu at #{width}px"
    end
  end

  private
    # Chrome doesn't make its window this narrow
    def resize_to(width, height: 800)
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
    end

    def bar_positions
      execute_script("document.getAnimations().forEach(animation => animation.finish())")
      [ find("nav a", exact_text: "Dashboard"), find("#current_user_email"), find_button("Sign out") ].flat_map do |element|
        element.evaluate_script("[ this.getBoundingClientRect().x, this.getBoundingClientRect().y ]")
      end
    end

    def press(key)
      page.driver.browser.action.send_keys(key).perform
    end

    # What Chrome tells a screen reader
    def announced_as_expanded?
      button = page.driver.browser.execute_cdp("Accessibility.getFullAXTree")["nodes"].find { |node| node.dig("role", "value") == "button" && node.dig("name", "value") == "Menu" }
      button["properties"].find { |property| property["name"] == "expanded" }&.dig("value", "value")
    end
end
