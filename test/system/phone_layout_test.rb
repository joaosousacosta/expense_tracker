require "application_system_test_case"

class PhoneLayoutTest < ApplicationSystemTestCase
  WIDTHS = [ 360, 390 ]

  setup { sign_in_through_form(users(:one)) }
  # The browser is shared with the tests that run after this one
  teardown { page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }

  test "the entries page fits" do
    visit entries_url
    assert_fits_a_phone "Entries", links: [ "Export CSV", "New entry" ]
  end

  test "the recurring entries page fits" do
    visit recurring_entries_url
    assert_fits_a_phone "Recurring entries", links: [ "New recurring entry" ]
  end

  test "the savings goals page fits" do
    visit savings_goals_url
    assert_fits_a_phone "Savings goals", links: [ "New goal" ]
  end

  test "the pages of categories, rules and imports fit" do
    { categories_url => [ "Categories", "New category" ], categorization_rules_url => [ "Rules", "New rule" ], imports_url => [ "Import", "Upload a statement" ] }.each do |url, (title, link)|
      visit url
      assert_fits_a_phone title, links: [ link ]
    end
  end

  test "the import page fits, with the preview scrolling inside its own box" do
    users(:one).categories.create!(name: "Household maintenance and repairs, garden and pool", kind: "expense")
    visit new_import_url
    attach_file "CSV file", file_fixture("statements/utf8_bom_signed.csv").to_s
    click_on "Upload"
    click_on "Show preview"
    assert_selector "#preview tbody tr", count: 3
    assert_fits_a_phone "Check the columns", links: [ "All imports" ]
    assert find("#preview .overflow-x-auto").evaluate_script("this.scrollWidth > this.clientWidth"), "the table is cut off instead of scrolling"
  end

  test "a long name without spaces wraps in the lists" do
    category = long_category(budget_limit: 100)
    category.entries.create!(amount: 300, date: Date.current, description: "PAYMENTREFERENCE" * 4)
    category.recurring_entries.create!(amount: 9, description: "Subscriptionrenewal" * 3, frequency: "monthly", starts_on: Date.current + 5)
    users(:one).savings_goals.create!(name: "Emergencyfund" * 4, target_amount: 900)
    users(:one).categorization_rules.create!(category: category, pattern: "paymentreference" * 4)

    { entries_url => [ "Entries", "PAYMENTREFERENCE" ], recurring_entries_url => [ "Recurring entries", "Subscriptionrenewal" ],
      savings_goals_url => [ "Savings goals", "Emergencyfund" ], categorization_rules_url => [ "Rules", "paymentreference" ],
      root_url => [ "Dashboard", "Householdmaintenance" ] }.each do |url, (title, long_text)|
      # The charts take a moment to shrink, so they start narrow
      resize_to WIDTHS.first
      visit url
      assert_text long_text
      # From 640px the buttons sit next to the text
      assert_fits_a_phone title, widths: [ *WIDTHS, 640 ]
      all("main button.rounded-full").each { |button| assert_operator button.rect.height, :<, 60, "#{button.text} takes more than one line in #{title}" }
    end
  end

  test "a long name without spaces wraps on the entry's page" do
    entry = long_category.entries.create!(amount: 300, date: Date.current, description: "PAYMENTREFERENCE" * 4)
    visit entry_url(entry)
    assert_fits_a_phone "Showing entry"
  end

  test "a long name without spaces wraps in the insights" do
    category = long_category
    (1..5).each { |months| category.entries.create!(amount: 10, date: Date.current << months, description: "Usual") }
    category.entries.create!(amount: 300, date: Date.current, description: "PAYMENTREFERENCE" * 4)
    visit insights_url
    assert_selector "#increases", text: category.name
    assert_selector "#unusual", text: "PAYMENTREFERENCE"
    assert_fits_a_phone "Insights"
  end

  test "a long column name leaves room for the values when correcting an imported row" do
    Tempfile.create([ "statement", ".csv" ]) do |file|
      file.write("Date,Description,Amount,ACCOUNTHOLDERIDENTIFICATIONREFERENCENUMBER\n2026-12-01,Coffee,-2.50,ABC\n")
      file.close
      visit new_import_url
      attach_file "CSV file", file.path
      click_on "Upload"
      click_on "Show preview"
      within("#preview") { click_on "Edit" }
      assert_fits_a_phone "Correct row"
      assert_operator find("dd", text: "Coffee").rect.height, :<, 30, "the values are squeezed"
    end
  end

  test "a long description without spaces wraps in the preview, without squeezing the short ones" do
    Tempfile.create([ "statement", ".csv" ]) do |file|
      file.write("Date,Description,Amount\n2026-12-01,#{"TRANSFERREFERENCE" * 4},-2.50\n2026-12-02,Coffee at the corner,-3.00\n")
      file.close
      visit new_import_url
      attach_file "CSV file", file.path
      click_on "Upload"
      click_on "Show preview"
      resize_to 390
      long, short = all("#preview tbody td:nth-child(3) > span", count: 2).to_a
      assert_operator long.rect.width, :<, 250, "the long description widens the table"
      assert_operator short.rect.height, :<, 30, "the short description is squeezed"
    end
  end

  test "a long email address wraps on the page of the sign-in link" do
    users(:one).reload.update!(email_address: "#{"longmailbox" * 5}@example.com")
    visit sign_in_link_url(token: users(:one).generate_token_for(:email_sign_in))
    assert_fits_a_phone "Finish signing in"
  end

  private
    def long_category(**attributes)
      users(:one).categories.create!(name: "Householdmaintenance" * 3, kind: "expense", **attributes)
    end

    # Chrome doesn't make its window this narrow
    def resize_to(width)
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 800, deviceScaleFactor: 1, mobile: false)
    end

    def assert_fits_a_phone(title, links: [], widths: WIDTHS)
      assert_selector "h1", text: title

      widths.each do |width|
        resize_to width
        assert_equal width, evaluate_script("window.innerWidth")

        visible = evaluate_script("document.documentElement.clientWidth")
        assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, visible, "#{title} scrolls sideways at #{width}px"
        links.each do |link|
          box = find("main").find_link(link, exact: true).rect
          assert_operator box.x + box.width, :<=, visible, "#{link} leaves the screen at #{width}px"
          assert_operator box.height, :<, 60, "#{link} takes more than one line at #{width}px"
        end
      end
    end
end
