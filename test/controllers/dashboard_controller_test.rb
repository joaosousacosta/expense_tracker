require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "should get index" do
    get root_url
    assert_response :success
  end

  test "layout links the compiled tailwind stylesheet" do
    get root_url
    assert_select "head link[rel=stylesheet][href*=?]", "tailwind"
  end

  test "index defaults to current month" do
    get root_url
    # This month's expense entry (Groceries/Food) shows up in the chart
    assert_select "#dashboard_charts script", text: /Food/
  end

  test "the chart and its list use each category's own colour" do
    categories(:food).update!(color: "#123456")
    get root_url
    assert_select "#dashboard_charts script", text: /"colors":\["#123456"\]/
    assert_select "#category_totals li", count: 1
    assert_select "#category_totals li", text: /Food\s+25\.50 €/
    assert_select "#category_totals li [style*=?]", "#123456"
  end

  test "the chart pairs every category with its colour, and escapes the names in the list" do
    categories(:food).update!(color: "#222222")
    { "<i>Fun</i>" => [ "#333333", 900 ], "Books" => [ "#111111", 5 ] }.each do |name, (color, amount)|
      users(:one).categories.create!(name: name, kind: "expense", color: color).entries.create!(amount: amount, date: Date.current, description: "Test")
    end

    get root_url
    assert_select "#dashboard_charts script", text: /"colors":\["#333333","#222222","#111111"\]/
    assert_select "#category_totals li span:nth-child(2)" do |names|
      assert_equal [ "<i>Fun</i>", "Food", "Books" ], names.map(&:text)
    end
  end

  test "index filters by month param" do
    get root_url(month: 1.month.ago.strftime("%Y-%m"))
    assert_response :success
    # Last month only has income (Paycheck), so the chart has no "Food"
    assert_select "#dashboard_charts script", text: /Food/, count: 0
  end

  test "malformed months fall back to the current one" do
    old = users(:one).categories.create!(name: "Last month only", kind: "expense")
    old.entries.create!(amount: 10, date: 1.month.ago, description: "Old")

    MALFORMED_MONTHS.each do |month|
      get root_url(month: month)
      assert_response :success, month.inspect
      assert_select "[data-controller=month-picker] summary", text: Date.current.strftime("%B %Y")
      assert_select "#dashboard_charts script", text: /Food/
      assert_select "#dashboard_charts script", text: /Last month only/, count: 0
    end
  end

  test "index shows the chart and budget headings in English" do
    categories(:food).update!(budget_limit: 100)
    get root_url
    assert_select "h2", "Expenses by category"
    assert_select "h2", "Expenses by day"
    assert_select "h2", "Budgets"
  end

  test "index shows budget progress for categories with a limit" do
    categories(:food).update!(budget_limit: 100)
    get root_url
    assert_response :success
    assert_match "26%", response.body
  end

  test "index warns when a budget is close to its limit" do
    categories(:food).update!(budget_limit: 30)
    get root_url
    assert_select "p", "Close to the budget limit."
  end

  test "index warns when a budget is exceeded" do
    categories(:food).update!(budget_limit: 20)
    get root_url
    assert_select "p", "Over budget!"
  end

  test "index shows a budget without spending at zero" do
    users(:one).categories.create!(name: "Books", kind: "expense", budget_limit: 50)
    get root_url
    assert_select "#budgets span", "0.00 € / 50.00 € — 0%"
  end

  test "index asks for the same queries whatever the number of budgets" do
    categories(:food).update!(budget_limit: 100)
    get root_url
    assert_no_difference(-> { count_queries { get root_url } }) { add_budgets(3) }
    assert_select "#budgets span", text: /%/, count: 4
  end

  test "only shows the current user's expenses and budgets" do
    categories(:rent).update!(budget_limit: 1000)
    get root_url
    refute_match "Rent", response.body
  end

  test "index has a quick entry dialog posting to quick_entry with the shown month" do
    month = 1.month.ago.strftime("%Y-%m")
    get root_url(month: month)
    assert_select "dialog#quick_entry_dialog form[action=?]", quick_entry_path do
      assert_select "input[type=hidden][name=month][value=?]", month
      assert_select "select#entry_category_id option", text: "Rent", count: 0
    end
    assert_select "#budgets"
    assert_select "#dashboard_charts"
    assert_select "#flash"
  end

  test "links to the insights of the shown month" do
    get root_url(month: "2026-03")
    assert_select "a[href=?]", insights_path(month: "2026-03"), text: "Insights"
  end

  test "redirects to sign in when not authenticated" do
    sign_out
    get root_url
    assert_redirected_to new_session_url
  end
end
