require "test_helper"

class QuickEntriesControllerTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    sign_in_as users(:one)
    categories(:food).update!(budget_limit: 100)
  end

  test "creating an entry refreshes the budgets, charts, form and flash with turbo streams" do
    assert_difference("Entry.count") do
      post quick_entry_url, params: quick_params(amount: 24.50), headers: STREAM
    end

    assert_response :success
    assert_equal "clear_cache", css_select("turbo-stream").first["action"]
    assert_turbo_stream action: "replace", target: "budgets" do
      assert_select "span", text: /50%/
    end
    assert_turbo_stream action: "replace", target: "dashboard_charts" do
      assert_select "#category_totals li", text: /Food\s+50\.00 €/
    end
    assert_turbo_stream action: "replace", target: "quick_entry_form" do
      assert_select "#error_explanation", count: 0
      assert_select "input#entry_description:not([value])"
    end
    assert_turbo_stream action: "update", target: "flash" do
      assert_select "#notice", text: "Entry was successfully created."
      assert_select "#flash", 0
    end
  end

  test "a quick entry asks for the same queries whatever the number of budgets" do
    create = -> { post quick_entry_url, params: quick_params, headers: STREAM }
    create.call
    assert_no_difference(-> { count_queries(&create) }) { add_budgets(3) }
    assert_select "#budgets span", text: /%/, count: 4
  end

  test "budgets in the response follow the month shown on the dashboard" do
    last_month = 1.month.ago.to_date
    post quick_entry_url, params: quick_params(amount: 10, date: last_month, month: last_month.strftime("%Y-%m")), headers: STREAM

    assert_turbo_stream action: "replace", target: "budgets" do
      assert_select "span", text: /10%/
    end
  end

  test "an invalid entry re-renders the form with errors and saves nothing" do
    assert_no_difference("Entry.count") do
      post quick_entry_url, params: quick_params(amount: ""), headers: STREAM
    end

    assert_response :unprocessable_content
    assert_turbo_stream action: "replace", target: "quick_entry_form", status: :unprocessable_content do
      assert_select "#error_explanation"
    end
    assert_no_turbo_stream action: "replace", target: "budgets", status: :unprocessable_content
    assert_turbo_stream action: "update", target: "flash", status: :unprocessable_content
  end

  test "an amount with more than two decimals is refused" do
    assert_no_difference("Entry.count") { post quick_entry_url, params: quick_params(amount: "0.001"), headers: STREAM }
    assert_response :unprocessable_content
    assert_select "#error_explanation li", "Amount must have at most two decimals"
  end

  test "a date out of range is refused" do
    assert_no_difference("Entry.count") { post quick_entry_url, params: quick_params(date: "0026-03-05"), headers: STREAM }
    assert_response :unprocessable_content
    assert_select "#error_explanation li", "Date must be greater than or equal to 1970-01-01"
  end

  test "cannot create an entry in another user's category" do
    assert_no_difference("Entry.count") do
      post quick_entry_url, params: quick_params(category_id: categories(:rent).id), headers: STREAM
    end
    assert_response :unprocessable_content
  end

  test "without turbo streams it falls back to redirecting to the dashboard" do
    post quick_entry_url, params: quick_params(amount: 5)
    assert_redirected_to root_url(month: Date.current.strftime("%Y-%m"))
  end

  test "a malformed month doesn't fail after the entry is saved" do
    MALFORMED_MONTHS.each do |month|
      assert_difference("Entry.count", 1, month.inspect) do
        post quick_entry_url, params: quick_params(month: month)
      end
      assert_redirected_to root_url(month: Date.current.strftime("%Y-%m"))

      post quick_entry_url, params: quick_params(month: month), headers: STREAM
      assert_response :success
    end
  end

  test "a malformed month doesn't fail when the entry is invalid" do
    MALFORMED_MONTHS.each do |month|
      assert_no_difference("Entry.count") do
        post quick_entry_url, params: quick_params(amount: "", month: month)
        assert_redirected_to root_url(month: Date.current.strftime("%Y-%m"))

        post quick_entry_url, params: quick_params(amount: "", month: month), headers: STREAM
        assert_response :unprocessable_content
      end
    end
  end

  test "requires authentication" do
    sign_out
    assert_no_difference("Entry.count") do
      post quick_entry_url, params: quick_params, headers: STREAM
    end
    assert_redirected_to new_session_url
  end

  test "an absurdly large amount is rejected, so the dashboard keeps working" do
    assert_no_difference("Entry.count") do
      post quick_entry_url, params: quick_params(amount: "1e400"), headers: STREAM
    end
    assert_response :unprocessable_content

    get root_url
    assert_response :success
  end

  private
    def quick_params(amount: 12, date: Date.current, category_id: categories(:food).id, month: Date.current.strftime("%Y-%m"))
      { month: month, entry: { amount: amount, date: date, description: "Coffee beans", category_id: category_id } }
    end
end
