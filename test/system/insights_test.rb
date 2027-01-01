require "application_system_test_case"

class InsightsTest < ApplicationSystemTestCase
  test "opens from the dashboard on the same month and changes month" do
    # Counted from the 15th, so a run on the 31st doesn't skip a month
    middle = Date.current.beginning_of_month + 14
    last_month = middle.prev_month
    [ 4, 3, 2 ].each { |n| categories(:food).entries.create!(date: middle << n, amount: 40, description: "Shop") }
    categories(:food).entries.create!(date: last_month, amount: 100, description: "Shop")
    sign_in_through_form(users(:one))

    visit root_url(month: last_month.strftime("%Y-%m"))
    click_on "Insights"
    assert_selector "h1", text: "Insights"
    assert_selector "summary", text: last_month.strftime("%B %Y")
    assert_text "You spent 100.00 € in #{last_month.strftime("%B %Y")}."
    assert_text "60.00 € more (150%)"

    find("[aria-label='Previous month']").click
    assert_text "You spent 40.00 € in #{(last_month << 1).strftime("%B %Y")}."
  end
end
