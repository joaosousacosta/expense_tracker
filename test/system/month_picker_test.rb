require "application_system_test_case"

class MonthPickerTest < ApplicationSystemTestCase
  setup do
    categories(:food).entries.create!(date: "2025-03-10", amount: 12, description: "Old bread")
    sign_in_through_form(users(:one))
    visit entries_url(month: "2026-01")
  end

  test "the arrows go one month back and forward" do
    find("[aria-label='Previous month']").click
    assert_selector "summary", text: "December 2025"
    find("[aria-label='Next month']").click
    assert_selector "summary", text: "January 2026"
  end

  test "a month of another year, then every month" do
    open_months
    find("[aria-label='Previous year']").click
    assert_no_selector "[data-month-picker-target=month][aria-current=true]"
    click_on "Mar"
    assert_selector "summary", text: "March 2025"
    assert_text "Old bread"
    assert_no_link "All months"

    open_months
    assert_selector "[aria-current=true]", text: "Mar"
    click_on "All months"
    assert_selector "summary", text: "All months"
    assert_text "Old bread"
    assert_text "Paycheck"
  end

  test "it closes with Esc, a click outside, when the focus leaves and before going back" do
    open_months
    find_link("All months").send_keys(:escape)
    assert_no_link "All months"
    assert_equal "January 2026", evaluate_script("document.activeElement.textContent.trim()")

    open_months
    find("#entries").click
    assert_no_link "All months"

    open_months
    find_link("All months").send_keys(:tab)
    assert_link "All months"
    page.driver.browser.switch_to.active_element.send_keys(:tab)
    assert_no_link "All months"

    open_months
    click_on "May"
    assert_selector "summary", text: "May 2026"
    go_back
    assert_selector "summary", text: "January 2026"
    assert_no_link "All months"
  end

  test "it opens on the year on screen, also after looking at another one" do
    open_months
    find("[aria-label='Previous year']").click
    assert_selector "[data-month-picker-target=year]", text: "2025"
    find("summary", text: "January 2026").send_keys(:escape)
    open_months
    assert_selector "[data-month-picker-target=year]", text: "2026"

    find("[aria-label='Previous year']").click
    click_on "May"
    assert_selector "summary", text: "May 2025"
    go_back
    assert_selector "summary", text: "January 2026"
    assert_no_selector "html[data-turbo-preview]"
    open_months
    assert_selector "[data-month-picker-target=year]", text: "2026"
    assert_selector "[aria-current=true]", text: "Jan"
  end

  private
    def open_months
      find("[data-controller=month-picker] summary").click
      assert_link "All months"
      assert_no_selector "#hint_entries"
    end
end
