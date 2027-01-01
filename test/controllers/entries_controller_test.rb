require "test_helper"

class EntriesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @entry = entries(:groceries)
    sign_in_as users(:one)
  end

  test "should get index" do
    get entries_url
    assert_response :success
  end

  test "should get new" do
    get new_entry_url
    assert_response :success
    assert_select "select#entry_category_id option[value='']", "Choose a category"
  end

  test "should create entry" do
    assert_difference("Entry.count") do
      post entries_url, params: { entry: { amount: @entry.amount, category_id: @entry.category_id, date: @entry.date, description: @entry.description } }
    end

    assert_redirected_to entry_url(Entry.last)
  end

  test "an amount with more than two decimals is refused and shown as typed" do
    assert_no_difference("Entry.count") do
      post entries_url, params: { entry: { amount: "0.001", category_id: @entry.category_id, date: @entry.date, description: "Gum" } }
    end
    assert_response :unprocessable_content
    assert_select "#error_explanation li", "Amount must have at most two decimals"
    assert_select "input[name='entry[amount]'][value='0.001']"

    patch entry_url(@entry), params: { entry: { amount: "12.345" } }
    assert_response :unprocessable_content
    assert_equal 25.5, @entry.reload.amount
  end

  test "a date out of range is refused" do
    assert_no_difference("Entry.count") do
      post entries_url, params: { entry: { amount: 5, category_id: @entry.category_id, date: "0026-03-05", description: "Gum" } }
    end
    assert_response :unprocessable_content
    assert_select "#error_explanation li", "Date must be greater than or equal to 1970-01-01"

    patch entry_url(@entry), params: { entry: { date: "20266-03-05" } }
    assert_response :unprocessable_content
    assert_equal Date.current, @entry.reload.date
  end

  test "should show entry" do
    get entry_url(@entry)
    assert_response :success
  end

  test "should get edit" do
    get edit_entry_url(@entry)
    assert_response :success
  end

  test "should update entry" do
    patch entry_url(@entry), params: { entry: { amount: @entry.amount, category_id: @entry.category_id, date: @entry.date, description: @entry.description } }
    assert_redirected_to entry_url(@entry)
  end

  test "should destroy entry" do
    assert_difference("Entry.count", -1) do
      delete entry_url(@entry)
    end

    assert_redirected_to entries_url
  end

  test "index responds to csv with all entries" do
    get entries_url(format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_includes response.headers["Content-Disposition"], "entries.csv"
    assert_match "date,description,category,kind,amount", response.body
    assert_match "Groceries", response.body
    assert_match "Paycheck", response.body
  end

  test "csv export neutralises a formula in the description" do
    entries(:groceries).update_columns(description: "=cmd|' /C calc'!A0")
    get entries_url(format: :csv)
    row = CSV.parse(response.body, headers: true).find { |r| r["description"].include?("cmd") }
    assert_equal "'=cmd|' /C calc'!A0", row["description"]
  end

  test "index filters entries by month param" do
    get entries_url(month: 1.month.ago.strftime("%Y-%m"))
    assert_response :success
    assert_match "Paycheck", response.body
    refute_match "Groceries", response.body
  end

  test "csv export respects month filter and names file after month" do
    month = 1.month.ago.strftime("%Y-%m")
    get entries_url(format: :csv, month: month)
    assert_response :success
    assert_match "Paycheck", response.body
    refute_match "Groceries", response.body
    assert_includes response.headers["Content-Disposition"], "entries-#{month}.csv"
  end

  test "a malformed month lists every entry, as if there was no filter" do
    MALFORMED_MONTHS.each do |month|
      get entries_url(month: month)
      assert_response :success, month.inspect
      assert_match "Paycheck", response.body
      assert_match "Groceries", response.body
      assert_select "[data-controller=month-picker] summary", text: "All months"
      assert_select "a[href=?]", entries_path(format: :csv), text: "Export CSV"

      get entries_url(format: :json, month: month)
      assert_equal users(:one).entries.count, response.parsed_body.size

      get entries_url(format: :csv, month: month)
      assert_match "Groceries", response.body
      assert_includes response.headers["Content-Disposition"], 'filename="entries.csv"'
    end
  end

  test "index shows formatted currency and category name" do
    get entries_url
    assert_match "25.50 €", response.body
    assert_match "Food", response.body
  end

  test "redirects to sign in when not authenticated" do
    sign_out
    get entries_url
    assert_redirected_to new_session_url
  end

  test "index and csv only include the current user's entries" do
    get entries_url
    refute_match "Landlord", response.body

    get entries_url(format: :csv)
    refute_match "Landlord", response.body
  end

  test "another user's entry is not found" do
    other = entries(:landlord)

    get entry_url(other)
    assert_response :not_found

    get edit_entry_url(other)
    assert_response :not_found

    patch entry_url(other), params: { entry: { description: "Hijacked" } }
    assert_response :not_found
    assert_equal "Landlord", other.reload.description

    assert_no_difference("Entry.count") { delete entry_url(other) }
    assert_response :not_found
  end

  test "cannot create an entry in another user's category" do
    assert_no_difference("Entry.count") do
      post entries_url, params: { entry: { amount: 10, date: Date.current, description: "Sneaky", category_id: categories(:rent).id } }
    end
    assert_response :unprocessable_content
  end

  test "cannot move an entry into another user's category" do
    patch entry_url(@entry), params: { entry: { category_id: categories(:rent).id } }
    assert_response :unprocessable_content
    assert_equal categories(:food), @entry.reload.category
  end

  test "update without category_id keeps the current category" do
    patch entry_url(@entry), params: { entry: { description: "Weekly shop" } }
    assert_redirected_to entry_url(@entry)
    assert_equal categories(:food), @entry.reload.category
  end

  test "new entry form only lists the current user's categories" do
    get new_entry_url
    assert_select "select#entry_category_id option", text: "Food"
    assert_select "select#entry_category_id option", text: "Rent", count: 0
  end

  test "JSON requests are scoped to the current user" do
    get entry_url(entries(:landlord), format: :json)
    assert_response :not_found

    assert_no_difference("Entry.count") do
      post entries_url(format: :json), params: { entry: { amount: 10, date: Date.current, description: "Sneaky", category_id: categories(:rent).id } }
    end
    assert_response :unprocessable_content
  end

  test "index renders each entry in its own turbo frame" do
    get entries_url
    assert_select "turbo-frame##{dom_id(@entry)}", text: /Groceries/
  end

  test "edit inside the entry's frame renders the form and a cancel link in that frame" do
    get edit_entry_url(@entry), headers: frame_header(@entry)
    assert_response :success
    assert_select "turbo-frame##{dom_id(@entry)} form[action=?]", entry_path(@entry)
    assert_select "turbo-frame##{dom_id(@entry)} a[href=?]", entry_path(@entry), text: "Cancel"
  end

  test "edit as a full page has no frame, so saving redirects instead of rendering a row" do
    get edit_entry_url(@entry)
    assert_select "turbo-frame##{dom_id(@entry)}", count: 0
    assert_select "a", text: "Cancel", count: 0
  end

  test "show inside the entry's frame returns just the row" do
    get entry_url(@entry), headers: frame_header(@entry)
    assert_response :success
    assert_select "turbo-frame##{dom_id(@entry)}", text: /Groceries/
    assert_select "nav", count: 0
  end

  test "update inside the entry's frame renders the updated row" do
    patch entry_url(@entry), params: { entry: { description: "Weekly shop" } }, headers: frame_header(@entry)
    assert_response :success
    assert_select "turbo-frame##{dom_id(@entry)}", text: /Weekly shop/
    assert_equal "Weekly shop", @entry.reload.description
  end

  test "invalid update inside the entry's frame re-renders the form with errors" do
    patch entry_url(@entry), params: { entry: { amount: -1 } }, headers: frame_header(@entry)
    assert_response :unprocessable_content
    assert_select "turbo-frame##{dom_id(@entry)} #error_explanation"
  end

  test "an entry moved out of the month on screen leaves the list, with a link to where it went" do
    update_date_in_list @entry, @entry.date << 1, month: month_of(@entry.date)

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_equal month_of(Date.current << 1), month_of(@entry.reload.date)
    assert_turbo_stream action: "clear_cache"
    assert_turbo_stream action: "remove", target: dom_id(@entry)
    assert_turbo_stream action: "update", target: "entry_moved" do
      assert_select "a[href=?]", entries_path(month: month_of(@entry.date)), text: @entry.date.strftime("%B %Y")
    end
  end

  test "an entry that still belongs in the list keeps its row" do
    { month_of(@entry.date) => @entry.date.beginning_of_month, nil => @entry.date << 1, "2026-13" => @entry.date << 2 }.each do |month, date|
      update_date_in_list @entry, date, month: month

      assert_response :success
      assert_equal "text/html", response.media_type
      assert_select "turbo-frame##{dom_id(@entry)}", text: /#{date}/
    end
  end

  test "the month on screen follows an inline edit through cancelling and errors" do
    month = month_of(@entry.date)
    get entries_url(month: month)
    assert_select "a[href=?]", edit_entry_path(@entry, month: month)

    get edit_entry_url(@entry, month: month), headers: frame_header(@entry)
    assert_select "input[type=hidden][name=month][value=?]", month
    assert_select "a[href=?]", entry_path(@entry, month: month), text: "Cancel"

    patch entry_url(@entry), params: { month: month, entry: { amount: -1 } }, headers: stream_header(@entry)
    assert_response :unprocessable_content
    assert_select "input[type=hidden][name=month][value=?]", month
    assert_select "a[href=?]", entry_path(@entry, month: month), text: "Cancel"

    get entry_url(@entry, month: month), headers: frame_header(@entry)
    assert_select "a[href=?]", edit_entry_path(@entry, month: month)
  end

  test "update from the full edit page still redirects even when turbo streams are accepted" do
    patch entry_url(@entry), params: { month: month_of(@entry.date), entry: { date: @entry.date << 1 } },
          headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_redirected_to entry_url(@entry)
  end

  test "destroy inside the entry's frame removes the row with a turbo stream" do
    assert_difference("Entry.count", -1) do
      delete entry_url(@entry), headers: frame_header(@entry).merge("Accept" => "text/vnd.turbo-stream.html, text/html")
    end
    assert_response :success
    assert_equal "clear_cache", css_select("turbo-stream").first["action"]
    assert_turbo_stream action: "remove", target: dom_id(@entry)
  end

  test "destroy from the show page still redirects even when turbo streams are accepted" do
    delete entry_url(@entry), headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_redirected_to entries_url
  end

  test "another user's entry is not found inside a frame either" do
    other = entries(:landlord)

    get edit_entry_url(other), headers: frame_header(other)
    assert_response :not_found

    patch entry_url(other), params: { entry: { description: "Hijacked" } }, headers: frame_header(other)
    assert_response :not_found
    assert_equal "Landlord", other.reload.description

    assert_no_difference("Entry.count") { delete entry_url(other), headers: frame_header(other) }
    assert_response :not_found
  end

  test "an absurdly large amount is rejected when creating and when editing inline" do
    assert_no_difference("Entry.count") do
      post entries_url, params: { entry: { amount: "1e400", date: Date.current, description: "Typo", category_id: categories(:food).id } }
    end
    assert_response :unprocessable_content

    patch entry_url(@entry), params: { entry: { amount: "1e400" } }, headers: frame_header(@entry)
    assert_response :unprocessable_content
    assert_select "#error_explanation"
  end

  private
    def frame_header(entry)
      { "Turbo-Frame" => dom_id(entry) }
    end

    # What Turbo sends when a form inside a frame is submitted
    def stream_header(entry)
      frame_header(entry).merge("Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml")
    end

    def update_date_in_list(entry, date, month:)
      patch entry_url(entry), params: { month: month, entry: { date: date } }.compact, headers: stream_header(entry)
    end

    def month_of(date) = date.strftime("%Y-%m")
end
