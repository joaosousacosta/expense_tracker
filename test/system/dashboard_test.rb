require "application_system_test_case"

class DashboardTest < ApplicationSystemTestCase
  test "charts render after signing in through the form and the code step" do
    sign_in_through_form(users(:one))

    assert_selector "h1", text: "Dashboard"
    assert_selector "canvas", count: 2
  end

  test "charts render after signing out and back in" do
    sign_in_through_form(users(:one))
    assert_selector "canvas", count: 2

    click_on "Sign out"
    assert_selector "h1", text: "Sign in"
    sign_in_through_form(users(:one))
    assert_selector "canvas", count: 2
  end

  test "charts render right after creating an account and setting up 2FA" do
    visit new_registration_url
    fill_in "Email address", with: "fresh@example.com"
    fill_in "Password", with: "a-long-passphrase"
    fill_in "Confirm password", with: "a-long-passphrase"
    click_on "Create account"
    set_up_two_factor

    # A new account has no data, so Chartkick swaps "Loading..." for "No data" instead of drawing;
    # either way it only happens if the chart scripts were allowed to run
    assert_text "No data", count: 2
    assert_no_text "Loading..."
  end

  test "quick entry updates the budget bars and charts without a page load" do
    categories(:food).update!(budget_limit: 100)
    sign_in_through_form(users(:one))
    assert_text "25.50 € / 100.00 € — 26%"
    mark_page

    click_on "Quick entry"
    within("dialog#quick_entry_dialog") do
      fill_in "Amount", with: "60"
      fill_in "Description", with: "Big shop"
      select "Food", from: "Category"
      click_on "Add entry"
    end

    assert_no_selector "dialog#quick_entry_dialog[open]"
    assert_text "Entry was successfully created."
    assert_text "85.50 € / 100.00 € — 86%"
    assert_text "Close to the budget limit."
    assert_selector "#category_totals li", text: /Food\s+85\.50 €/
    assert_selector "canvas", count: 2
    assert page_not_reloaded?
  end

  test "a quick entry's message goes into a region that was already on the page" do
    sign_in_through_form(users(:one))
    execute_script("document.querySelector('#flash[role=status]').alreadyThere = true")

    click_on "Quick entry"
    within("dialog#quick_entry_dialog") do
      fill_in "Amount", with: "60"
      fill_in "Description", with: "Big shop"
      select "Food", from: "Category"
      click_on "Add entry"
    end

    assert_selector "#flash[role=status] #notice", text: "Entry was successfully created."
    assert evaluate_script("document.querySelector('#flash').alreadyThere")
  end

  test "going back to the list after a quick entry shows the new entry" do
    sign_in_through_form(users(:one))
    mark_page
    click_on "Entries"
    assert_text "Paycheck"
    click_on "Dashboard"
    assert_selector "h1", text: "Dashboard"
    assert_no_selector "html[data-turbo-preview]"

    click_on "Quick entry"
    within("dialog#quick_entry_dialog") do
      fill_in "Amount", with: "60"
      fill_in "Description", with: "Big shop"
      select "Food", from: "Category"
      click_on "Add entry"
    end
    assert_text "Entry was successfully created."

    go_back
    assert_selector "h1", text: "Entries"
    assert_text "Big shop"
    assert page_not_reloaded?
  end

  test "going back to the dashboard after a quick entry doesn't repeat its message" do
    sign_in_through_form(users(:one))
    mark_page

    click_on "Quick entry"
    within("dialog#quick_entry_dialog") do
      fill_in "Amount", with: "60"
      fill_in "Description", with: "Big shop"
      select "Food", from: "Category"
      click_on "Add entry"
    end
    assert_text "Entry was successfully created."
    click_on "Entries"
    assert_text "Big shop"

    go_back
    assert_selector "h1", text: "Dashboard"
    assert_selector "#category_totals li", text: /Food\s+85\.50 €/
    assert_no_text "Entry was successfully created."
    assert page_not_reloaded?
  end

  test "quick entries leave no replaced chart behind" do
    sign_in_through_form(users(:one))
    assert_selector "canvas", count: 2

    [ "35.50 €", "45.50 €" ].each do |total|
      click_on "Quick entry"
      within("dialog#quick_entry_dialog") do
        fill_in "Amount", with: "10"
        fill_in "Description", with: "Snack"
        select "Food", from: "Category"
        click_on "Add entry"
      end
      assert_selector "#category_totals li", text: /Food\s+#{total}/
    end

    assert_selector "canvas", count: 2
    assert_equal [ true, true ], evaluate_script("Object.values(Chart.instances).map(chart => chart.canvas.isConnected)")
  end

  test "quick entry keeps the dialog open and shows errors when invalid" do
    sign_in_through_form(users(:one))

    click_on "Quick entry"
    within("dialog#quick_entry_dialog") do
      fill_in "Amount", with: ""
      click_on "Add entry"
      assert_selector "#error_explanation[role=alert]"
    end
    assert_selector "dialog#quick_entry_dialog[open]"
  end
end
