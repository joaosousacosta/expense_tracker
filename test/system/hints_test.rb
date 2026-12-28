require "application_system_test_case"

class HintsTest < ApplicationSystemTestCase
  setup { sign_in_through_form(users(:one)) }
  # The browser is shared with the tests that run after this one
  teardown do
    page.driver.browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: false)
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "the hint opens under the title, pushes the page down and closes" do
    visit entries_url
    assert_no_selector "#hint_entries"
    list = find("#entries").rect.y

    toggle "Entries"
    assert_selector "#hint_entries", text: "Export CSV downloads the month you chose"
    hint = find("#hint_entries").rect
    assert_operator hint.y, :>=, find("h1").rect.y + find("h1").rect.height
    assert_operator find("#entries").rect.y, :>=, hint.y + hint.height
    assert_operator find("#entries").rect.y, :>, list

    toggle "Entries"
    assert_no_selector "#hint_entries"
  end

  test "it works from the keyboard and says whether it is open" do
    visit entries_url
    assert_equal false, announced_as_expanded?
    button("Entries").send_keys(:enter)
    assert_selector "#hint_entries"
    assert_equal true, announced_as_expanded?

    within("#hint_entries") { find_button("Close").send_keys(:enter) }
    assert_no_selector "#hint_entries"
    assert_equal false, announced_as_expanded?
    assert_equal "Help: Entries", evaluate_script("document.activeElement.ariaLabel")
  end

  test "it opens and closes without JavaScript, with no button that does nothing" do
    page.driver.browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: true)
    visit entries_url
    toggle "Entries"
    assert_selector "#hint_entries", text: "New entry"
    assert_no_button "Close"
    toggle "Entries"
    assert_no_selector "#hint_entries"
  end

  test "going back doesn't bring it back open" do
    visit entries_url
    mark_page
    toggle "Entries"
    assert_selector "#hint_entries"
    click_on "Goals"
    assert_selector "h1", text: "Savings goals"

    go_back
    assert_selector "h1", text: "Entries"
    assert_no_selector "#hint_entries"
    assert page_not_reloaded?
  end

  test "it stays open while the rows of the preview are worked on" do
    visit new_import_url
    attach_file "CSV file", file_fixture("statements/utf8_bom_signed.csv").to_s
    click_on "Upload"
    click_on "Show preview"
    assert_selector "#preview tbody tr", count: 3
    assert_no_selector "#hint_preview"

    toggle "Preview"
    first("#preview tbody tr").click_on "Skip"
    assert_selector "#preview_summary", text: "1 skipped"
    assert_selector "#hint_preview"
    assert_no_selector "#hint_check_the_columns"

    within("#hint_preview") { click_on "Close" }
    assert_no_selector "#hint_preview"
  end

  test "open hints fit a phone, with a button big enough to tap" do
    goal = users(:one).savings_goals.create!(name: "Emergencyfund" * 6, target_amount: 900)
    import = Import.from_upload(users(:one), uploaded("Date,Description,Amount\n2026-03-02,Coffee,-3.50\n"))
    assert import.update_mapping(date_column: 0, description_column: 1, amount_column: 2, number_format: "us")

    [ [ root_url, "Dashboard" ], [ entries_url, "Entries" ], [ recurring_entries_url, "Recurring entries" ], [ savings_goals_url, "Savings goals" ],
      [ savings_goal_url(goal), "Savings goal" ], [ categories_url, "Categories" ], [ categorization_rules_url, "Rules" ], [ imports_url, "Import" ],
      [ import_url(import), "Check the columns" ], [ import_url(import), "Preview" ], [ insights_url, "Insights" ],
      [ recovery_codes_url, "Recovery codes" ], [ entry_url(entries(:groceries)), "Receipt" ] ].each do |url, about|
      # The charts take a moment to shrink, so they start narrow
      resize_to 360
      visit url
      toggle about
      assert_selector "#hint_#{about.parameterize(separator: "_")}"
      visible = evaluate_script("document.documentElement.clientWidth")
      assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, visible, "#{about} scrolls sideways"
      box = button(about).rect
      assert_operator [ box.width, box.height ].min, :>=, 44
      assert_operator box.x + box.width, :<=, visible
    end
  end

  private
    def button(about) = find("summary[aria-label='Help: #{about}']")

    def toggle(about) = button(about).click

    def resize_to(width)
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 800, deviceScaleFactor: 1, mobile: false)
    end

    # What Chrome tells a screen reader
    def announced_as_expanded?
      node = page.driver.browser.execute_cdp("Accessibility.getFullAXTree")["nodes"].find { |candidate| candidate.dig("name", "value") == "Help: Entries" }
      node["properties"].find { |property| property["name"] == "expanded" }&.dig("value", "value")
    end
end
