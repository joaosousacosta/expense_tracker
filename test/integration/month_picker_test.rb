require "test_helper"

class MonthPickerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "each page that shows a month links to the ones next to it and to the twelve of its year" do
    [ root_path, entries_path, insights_path ].each do |path|
      get path, params: { month: "2026-01" }
      assert_select "[data-controller=month-picker]", count: 1 do
        assert_select "summary", text: "January 2026"
        assert_select "a[aria-label='Previous month'][href=?]", "#{path}?month=2025-12"
        assert_select "a[aria-label='Next month'][href=?]", "#{path}?month=2026-02"
        assert_select "a[data-month-picker-target=month]", count: 12
        assert_select "a[aria-current=true][href=?]", "#{path}?month=2026-01", text: "Jan", count: 1
      end
    end
  end

  test "only the entries can show every month at once" do
    get entries_path
    assert_select "summary", text: "All months"
    assert_select "a[aria-label='Previous month'], a[aria-label='Next month']", count: 0
    assert_select "a[aria-current=true][href=?]", entries_path, text: "All months", count: 1

    get entries_path(month: "2026-01")
    assert_select "a[href=?]:not([aria-current])", entries_path, text: "All months"

    [ root_path, insights_path ].each do |path|
      get path
      assert_select "summary", text: Date.current.strftime("%B %Y")
      assert_select "a", text: "All months", count: 0
    end
  end
end
