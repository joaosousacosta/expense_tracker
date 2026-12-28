require "application_system_test_case"

class EntriesTest < ApplicationSystemTestCase
  test "signing in and creating an entry from the entries list" do
    sign_in_through_form(users(:one))

    click_on "Entries"
    click_on "New entry"

    fill_in "Amount", with: "42.50"
    fill_in "Date", with: Date.current
    fill_in "Description", with: "Weekly market"
    select "Food", from: "Category"
    click_on "Create Entry"

    assert_text "Entry was successfully created."
    assert_text "Weekly market"

    click_on "Back to entries"
    assert_text "Weekly market"
  end

  test "editing an entry inline without leaving the list" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    mark_page

    within("turbo-frame#entry_#{entries(:groceries).id}") do
      click_on "Edit"
      fill_in "Description", with: "Corner shop"
      click_on "Update Entry"
      assert_text "Corner shop"
      assert_no_button "Update Entry"
    end

    assert_current_path entries_path
    assert page_not_reloaded?
  end

  test "saving from the full edit page still redirects to the entry" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    within("turbo-frame#entry_#{entries(:groceries).id}") { click_on "Show" }
    click_on "Edit this entry"

    fill_in "Description", with: "Market run"
    click_on "Update Entry"

    assert_text "Entry was successfully updated."
    assert_selector "h1", text: "Showing entry"
    assert_text "Market run"
  end

  test "cancelling an inline edit puts the row back" do
    sign_in_through_form(users(:one))
    click_on "Entries"

    within("turbo-frame#entry_#{entries(:groceries).id}") do
      click_on "Edit"
      click_on "Cancel"
      assert_text "Groceries"
      assert_no_button "Update Entry"
    end
  end

  test "deleting an entry removes its row without leaving the list" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    mark_page

    within("turbo-frame#entry_#{entries(:groceries).id}") { click_on "Destroy" }
    within("dialog[open]") { click_on "Delete" }

    assert_no_selector "turbo-frame#entry_#{entries(:groceries).id}"
    assert_current_path entries_path
    assert page_not_reloaded?
  end

  test "deleting the only entry of the month says the list is empty" do
    visit_this_month
    assert_no_text "No entries found."

    destroy_entry entries(:groceries)

    assert_text "No entries found."
    assert page_not_reloaded?
  end

  test "deleting the only entry of the month after cancelling an edit says the list is empty" do
    visit_this_month
    within("turbo-frame#entry_#{entries(:groceries).id}") do
      click_on "Edit"
      click_on "Cancel"
      assert_no_button "Update Entry"
    end

    destroy_entry entries(:groceries)

    assert_text "No entries found."
    assert page_not_reloaded?
  end

  test "the list only says it is empty once every entry is deleted" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    assert_selector "h1", text: "Entries"
    mark_page

    destroy_entry entries(:groceries)
    assert_text "Paycheck"
    assert_no_text "No entries found."

    destroy_entry entries(:paycheck)
    assert_text "No entries found."
    assert page_not_reloaded?
  end

  test "moving an entry to another month takes it off the month's list and links to where it went" do
    entries(:groceries).category.entries.create!(amount: 4, date: Date.current, description: "Coffee")
    visit_this_month
    last_month = Date.current << 1

    move_entry entries(:groceries), last_month

    assert_no_selector "turbo-frame#entry_#{entries(:groceries).id}"
    assert_text "Entry moved to #{last_month.strftime("%B %Y")}."
    assert_text "Coffee"
    assert_no_text "No entries found."
    assert page_not_reloaded?

    click_on last_month.strftime("%B %Y")
    assert_text "Paycheck"
    assert_text "Groceries"
    assert_no_text "Entry moved to"
  end

  test "moving the only entry of the month, after cancelling and after an error, says the list is empty" do
    visit_this_month
    within("turbo-frame#entry_#{entries(:groceries).id}") do
      click_on "Edit"
      click_on "Cancel"
      assert_no_button "Update Entry"
    end

    move_entry entries(:groceries), Date.current << 1, amount: "-1"
    within("turbo-frame#entry_#{entries(:groceries).id}") do
      assert_text "Amount must be greater than 0"
      fill_in "Amount", with: "5"
      click_on "Update Entry"
    end

    assert_text "No entries found."
    assert_text "Entry moved to"
    assert page_not_reloaded?
  end

  test "going back after moving an entry doesn't show the lists as they were" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    assert_text "Paycheck"
    this_month = entries_path(month: Date.current.strftime("%Y-%m"))
    execute_script("Turbo.visit(arguments[0])", this_month)
    assert_no_text "Paycheck"

    move_entry entries(:groceries), Date.current << 2
    assert_text "Entry moved to"

    go_back
    assert_text "Paycheck"
    within("turbo-frame#entry_#{entries(:groceries).id}") { assert_text (Date.current << 2).to_s }

    go_forward
    assert_text "No entries found."
    assert_no_text "Entry moved to"
  end

  test "going back to the dashboard after deleting an entry doesn't show it in the totals" do
    sign_in_through_form(users(:one))
    assert_selector "#category_totals li", text: "Food"
    mark_page
    click_on "Entries"
    assert_selector "h1", text: "Entries"
    destroy_entry entries(:groceries)

    go_back
    assert_selector "h1", text: "Dashboard"
    assert_no_selector "#category_totals"
    assert page_not_reloaded?
  end

  test "moving an entry to another month keeps its row when every month is listed" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    assert_selector "h1", text: "Entries"
    mark_page

    move_entry entries(:groceries), Date.current << 2

    within("turbo-frame#entry_#{entries(:groceries).id}") do
      assert_no_button "Update Entry"
      assert_text (Date.current << 2).to_s
    end
    assert_no_text "Entry moved to"
    assert page_not_reloaded?
  end

  private
    def move_entry(entry, date, amount: nil)
      within("turbo-frame#entry_#{entry.id}") do
        click_on "Edit"
        fill_in "Amount", with: amount if amount
        fill_in "Date", with: date
        click_on "Update Entry"
      end
    end

    def visit_this_month
      sign_in_through_form(users(:one))
      visit entries_url(month: Date.current.strftime("%Y-%m"))
      assert_text "Groceries"
      assert_no_text "Paycheck"
      mark_page
    end

    def destroy_entry(entry)
      row = "turbo-frame#entry_#{entry.id}"
      within(row) { click_on "Destroy" }
      within("dialog[open]") { click_on "Delete" }
      assert_no_selector row
    end
end
