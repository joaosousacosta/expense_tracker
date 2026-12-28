require "test_helper"

class ImportsControllerTest < ActionDispatch::IntegrationTest
  CSV_TEXT = "Date,Description,Amount\n2026-03-02,Local Market,-45.30\n2026-03-05,March payroll,\"1,250.00\"\n2026-03-06,Corner bakery,-3.50\n"

  setup do
    @user = users(:one)
    sign_in_as @user
  end

  def csv_upload(text = CSV_TEXT, name: "statement.csv")
    Rack::Test::UploadedFile.new(StringIO.new(text.b), "text/csv", original_filename: name)
  end

  def create_import(text = CSV_TEXT, user: @user)
    Import.from_upload(user, uploaded(text))
  end

  def mapping(**overrides)
    { import: { header_row: 0, number_format: "us", date_column: 0, description_column: 1, amount_column: 2 }.merge(overrides) }
  end

  test "everything needs a signed-in user" do
    import = create_import
    sign_out
    [ [ :get, imports_path ], [ :get, new_import_path ], [ :post, imports_path ], [ :get, import_path(import) ],
      [ :patch, import_path(import) ], [ :delete, import_path(import) ] ].each do |verb, path|
      public_send(verb, path)
      assert_redirected_to new_session_path, "#{verb} #{path}"
    end
    assert Import.exists?(import.id)
  end

  test "index lists only the user's live imports" do
    mine = create_import
    create_import(user: users(:two))
    expired = create_import
    expired.update_columns(created_at: 25.hours.ago)

    get imports_path
    assert_response :success
    assert_select "#import_#{mine.id}"
    assert_select "[id^=import_]", count: 1
  end

  test "new shows the upload form with the limits" do
    get new_import_path
    assert_response :success
    assert_select "form[enctype='multipart/form-data'] input[type=file][name=file]"
    assert_match "1 MB", response.body
    assert_match "2000 lines", response.body
  end

  test "an upload creates an import and goes to the mapping" do
    assert_difference("@user.imports.count", 1) { post imports_path, params: { file: csv_upload } }
    import = @user.imports.last
    assert_redirected_to import_path(import)
    follow_redirect!
    assert_response :success
    assert_select "select[name='import[date_column]'] option[selected]", text: "Date"
  end

  test "an upload writes nothing to entries" do
    assert_no_difference("Entry.count") { post imports_path, params: { file: csv_upload } }
  end

  test "refused uploads show a fixed message, keep nothing and give 422" do
    secret = "SECRET-DESCRIPTION"
    [ "a,b,c\n#{secret},2\n", "a,b\n1,2\0\n", "a,b\n" * 2001, "x" * (Import::MAX_BYTES + 1) ].each do |text|
      assert_no_difference("Import.count") { post imports_path, params: { file: csv_upload(text) } }
      assert_response :unprocessable_content
      assert_select "#alert"
      assert_no_match secret, response.body
    end
  end

  test "a missing or non-file param is refused, not a 500" do
    [ {}, { file: "text" }, { file: [ "a" ] }, { file: { a: "b" } }, { file: "" } ].each do |params|
      assert_no_difference("Import.count") { post imports_path, params: params }
      assert_response :unprocessable_content
    end
  end

  test "uploads are limited per user" do
    10.times { |i| post imports_path, params: { file: csv_upload("a,b\n1,2\n" * (i + 1)) }; Import.where(user: @user).destroy_all }
    assert_no_difference("Import.count") { post imports_path, params: { file: csv_upload } }
    assert_redirected_to new_import_path
    assert_equal "Try again later.", flash[:alert]
  end

  test "the upload limit is per user" do
    10.times { post imports_path, params: { file: csv_upload } }
    Import.destroy_all
    sign_out
    sign_in_as users(:two)
    assert_difference("users(:two).imports.count", 1) { post imports_path, params: { file: csv_upload } }
  end

  test "the fourth waiting import is refused" do
    3.times { create_import }
    assert_no_difference("Import.count") { post imports_path, params: { file: csv_upload } }
    assert_response :unprocessable_content
    assert_match "earlier import", response.body
  end

  test "show before mapping asks to check the columns and shows no preview" do
    import = create_import
    get import_path(import)
    assert_response :success
    assert_select "#preview", count: 0
    assert_select "select[name='import[number_format]']"
  end

  test "an unproven number format is asked, not guessed" do
    import = create_import("Date,Description,Amount\n2026-03-02,A,\"1,000\"\n")
    get import_path(import)
    assert_select "select[name='import[number_format]'] option[selected]", count: 0
    assert_match "1,000", response.body
  end

  test "a proven number format is preselected" do
    import = create_import("Date;Description;Amount\n02/03/2026;A;\"1.234,56\"\n")
    get import_path(import)
    assert_select "select[name='import[number_format]'] option[selected][value=eu]"
  end

  test "saving the mapping shows the preview with the rules applied" do
    import = create_import
    patch import_path(import), params: mapping
    assert_redirected_to import_path(import)
    assert import.reload.mapped?

    follow_redirect!
    assert_select "#preview"
    assert_select "#preview tbody tr", count: 3
    assert_select "#preview tbody tr:nth-child(1)", text: /Local Market.*-45\.30.*Food/m
    assert_select "#preview tbody tr:nth-child(3)", text: /Corner bakery.*needs a category/mi
    assert_select "#preview_summary", text: /2 ready|1 needs a category/i
  end

  test "an invalid mapping is shown again with fixed messages" do
    import = create_import
    patch import_path(import), params: mapping(date_column: 99, number_format: "")
    assert_response :unprocessable_content
    assert_not import.reload.mapped?
    assert_select "#error_explanation"
  end

  test "tampered mapping params are refused, not a 500" do
    import = create_import
    [ mapping(date_column: "abc"), { import: "x" }, {}, mapping(header_row: "x") ].each do |params|
      patch import_path(import), params: params
      assert_includes [ 400, 422 ], response.status, params.inspect
    end
    assert_not import.reload.mapped?
  end

  test "an array where a column is expected is dropped, not stored" do
    import = create_import
    patch import_path(import), params: mapping(amount_column: [ 1 ])
    assert_equal 2, import.reload.amount_column
  end

  test "only mapping fields can be set" do
    import = create_import
    other = create_import(user: users(:two))
    patch import_path(import), params: { import: mapping[:import].merge(user_id: users(:two).id, purged_at: Time.current, mapped_at: nil, signature: "x") }
    assert_equal @user, import.reload.user
    assert_nil import.purged_at
    assert_not_equal "x", import.signature
    assert_equal users(:two), other.reload.user
  end

  test "choosing another header row re-reads the file and resets the mapping" do
    import = create_import("Period,x,y\nDate,Description,Amount\n2026-03-02,A,1.00\n")
    patch import_path(import), params: mapping(header_row: 1)
    assert_redirected_to import_path(import)
    assert_equal 1, import.reload.header_row
    assert_equal %w[Date Description Amount], import.headers
    assert_not import.mapped?
  end

  test "a header found below a long introduction is selected, and its columns can be saved" do
    import = create_import((1..12).map { "Info #{_1}\n" }.join + CSV_TEXT + "2026-03-07,Last,-1.00\n" * 10)
    get import_path(import)

    assert_select "#import_header_row option[selected]", text: /\ARow 13: Date, Description, Amount/
    assert_equal (12..24).map(&:to_s), css_select("#import_header_row option").map { _1["value"] }, "only lines that can be a header"

    patch import_path(import), params: mapping(header_row: css_select("#import_header_row option[selected]").first["value"])
    assert import.reload.mapped?
  end

  test "a header below lines as wide as the data can be chosen, and thirty lines are offered" do
    import = create_import((1..29).map { "Info #{_1},,\n" }.join + CSV_TEXT + "2026-03-04,Last,-1.00\n" * 5)
    get import_path(import)
    assert_equal (0..29).map(&:to_s), css_select("#import_header_row option").map { _1["value"] }

    patch import_path(import), params: mapping(header_row: 29)
    assert_equal 29, import.reload.header_row
    get import_path(import)
    assert_select "#import_header_row option", count: 30
    assert_select "#import_header_row option[value='0']", { count: 1 }, "an earlier line can still be chosen"
    assert_select "#import_header_row option[selected]", text: /\ARow 30: Date/
  end

  test "the last line is not offered as the header, and a hand-made request can't choose it" do
    import = create_import
    get import_path(import)
    assert_equal %w[0 1 2], css_select("#import_header_row option").map { _1["value"] }

    patch import_path(import), params: mapping(header_row: 3)
    assert_response :unprocessable_content
    assert_select "#error_explanation", text: /is not a valid header row/
    assert_equal [ 0, 3 ], [ import.reload.header_row, import.row_count ]
  end

  test "an import already stored with no rows below its header still opens" do
    import = create_import
    import.update!(header_row: 3, row_count: 0)
    get import_path(import)
    assert_response :success
    assert_select "#import_header_row option[selected]", text: /\ARow 4: /

    import.update!(date_column: 0, description_column: 1, amount_column: 2, number_format: "us", mapped_at: Time.current)
    get import_path(import)
    assert_response :success
    assert_select "#preview_summary", text: /0 ready/
  end

  test "an import that goes away while its page is loading is a 404" do
    changes = { "confirmed or purged" => ->(import) { Import.find(import.id).purge! }, "discarded" => ->(import) { Import.find(import.id).destroy! } }
    changes.each do |name, change|
      [ true, false ].each do |mapped|
        import = create_import
        patch import_path(import), params: mapping if mapped

        after_calling(ImportsController, :set_import, -> { change.call(import) }) { get import_path(import) }
        assert_response :not_found, "#{name}, mapped: #{mapped}"
      end
    end
  end

  test "an import that goes away while its columns are being saved is a 404" do
    import = create_import
    after_calling(ImportsController, :set_import, -> { Import.find(import.id).destroy! }) { patch import_path(import), params: mapping(header_row: 1) }
    assert_response :not_found

    import = create_import
    after_calling(Import, :update_mapping, -> { Import.find(import.id).destroy! }) { patch import_path(import), params: mapping(date_column: 9) }
    assert_response :not_found
  end

  test "the current header row is offered even when it is past the others" do
    import = create_import("Info,,\n" * 35 + CSV_TEXT)
    patch import_path(import), params: mapping(header_row: 35)
    get import_path(import)

    assert_select "#import_header_row option", count: 31
    assert_select "#import_header_row option[selected]", text: /\ARow 36: Date/
  end

  test "the preview is limited to 100 rows and can be reduced to the problems" do
    rows = (1..150).map { |i| "2026-03-02,#{i.even? ? 'Local Market' : 'Corner bakery'} #{i},-1.00\n" }.join
    import = create_import("Date,Description,Amount\n" + rows)
    patch import_path(import), params: mapping
    get import_path(import)
    assert_select "#preview tbody tr", count: 100
    get import_path(import, only: "problems")
    assert_select "#preview tbody tr", count: 75
    assert_select "#preview tbody tr", text: /Local Market/, count: 0
  end

  test "cells are escaped and formulas are only text" do
    import = create_import("Date,Description,Amount\n2026-03-02,\"<script>alert(1)</script>\",-1.00\n2026-03-02,\"=HYPERLINK(\"\"http://x\"\")\",-1.00\n")
    patch import_path(import), params: mapping
    get import_path(import)
    assert_no_match "<script>alert", response.body
    assert_match "&lt;script&gt;", response.body
  end

  test "headers, option labels and sample values are escaped once and never as markup" do
    import = create_import("Date,\"<script>alert(1)</script>\",A&B\n2026-03-02,x,\"1,000\"\n")
    get import_path(import)
    assert_no_match "<script>alert", response.body
    assert_match "A&amp;B", response.body
    assert_no_match "A&amp;amp;B", response.body
  end

  test "another user's import is a 404 for every action and is left alone" do
    theirs = create_import(user: users(:two))
    get import_path(theirs)
    assert_response :not_found
    patch import_path(theirs), params: mapping
    assert_response :not_found
    assert_no_difference("Import.count") { delete import_path(theirs) }
    assert_response :not_found
    assert_not theirs.reload.mapped?
  end

  test "an expired or purged import is a 404" do
    old = create_import
    old.update_columns(created_at: 25.hours.ago)
    get import_path(old)
    assert_response :not_found
    purged = create_import
    purged.update_columns(purged_at: Time.current)
    patch import_path(purged), params: mapping
    assert_response :not_found
  end

  test "another user's mapping is never copied" do
    other = create_import(user: users(:two))
    assert other.update_mapping(number_format: "us", date_column: 0, description_column: 1, amount_column: 2)
    assert_nil create_import.number_format
  end

  test "discarding deletes the import and its rows" do
    import = create_import
    assert_difference("ImportRow.count", -4) do
      assert_difference("Import.count", -1) { delete import_path(import) }
    end
    assert_redirected_to imports_path
    assert_equal 303, response.status
  end

  test "the discard button uses our confirmation dialog, without any cell text" do
    import = create_import
    get imports_path
    assert_select "button[data-turbo-confirm][data-confirm-title='Discard this import?']"
    assert_no_match "Local Market", response.body
    assert_no_match "Local Market", css_select("[data-turbo-confirm]").map(&:to_s).join
  end

  test "the statement is not written to the log" do
    marker = "ZZ-LOG-MARKER-9137"
    log = Rails.root.join("log/test.log")
    start = File.size(log)
    post imports_path, params: { file: csv_upload("Date,Description,Amount\n2026-03-02,#{marker},-1.00\n", name: "#{marker}.csv") }
    Rails.logger.flush if Rails.logger.respond_to?(:flush)
    written = File.binread(log, File.size(log) - start, start)
    assert_match "[FILTERED]", written
    assert_no_match marker, written
  end

  test "file, cells and headers are filtered parameters" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "file" => "[FILTERED]", "cells" => "[FILTERED]", "headers" => "[FILTERED]" }, filter.filter({ "file" => "x", "cells" => "x", "headers" => "x" }))
  end
  test "the preview offers categories of the row's kind, skip, edit and a confirm button with the count" do
    import = create_import
    patch import_path(import), params: mapping
    get import_path(import)

    assert_select "#preview tbody tr:nth-child(3) select[name='row[category_id]']" do
      assert_select "option", text: "Food"
      assert_select "option", text: "Salary", count: 0
      assert_select "option", text: "Rent", count: 0
    end
    assert_select "#preview tbody tr:nth-child(1) option[selected]", text: "Rule: Food"
    assert_select "#preview tbody tr button", text: "Skip", count: 3
    assert_select "#preview tbody tr a", text: "Edit", count: 3
    assert_select "#preview tbody tr:nth-child(2) button[aria-label='Skip row 2']", text: "Skip"
    assert_select "#preview tbody tr:nth-child(2) a[aria-label='Edit row 2']", text: "Edit"
    assert_select "form[action=?]", import_bulk_category_path(import)
    assert_select "form[action=?]", import_confirmation_path(import) do
      assert_select "input[name=digest][value=?]", Import.find(import.id).preview.digest
      assert_select "button", text: "Add 2 entries"
    end
    assert_match "1 row will be left out", response.body
  end

  test "every row can be reached page by page, and a silly page number is clamped" do
    rows = (1..150).map { |i| "2026-03-02,Local Market #{i},-1.00\n" }.join
    import = create_import("Date,Description,Amount\n" + rows)
    patch import_path(import), params: mapping

    get import_path(import, page: 2)
    assert_select "#preview tbody tr", count: 50
    assert_select "#preview tbody tr:first-child td:first-child", text: "101"
    assert_select "#preview form[action=?]", import_row_path(import, import.rows.find_by!(position: 101), page: 2)
    assert_select "a", text: "Previous page"

    { "0" => "1", "-3" => "1", "abc" => "1", "99" => "101" }.each do |page, first|
      get import_path(import, page: page)
      assert_select "#preview tbody tr:first-child td:first-child", text: first
    end
  end

  # Turbo only refreshes in place when a change redirects to the address the browser is on
  test "the rows send back the page in the address, also when it is the first or no longer exists" do
    import = create_import("Date,Description,Amount\n" + (1..101).map { |i| "2026-03-02,Kiosk #{i},-1.00\n" }.join)
    patch import_path(import), params: mapping

    { {} => 1, { page: 1 } => 1, { page: 1, only: "problems" } => 1, { page: 9, only: "problems" } => 101 }.each do |position, number|
      get import_path(import, position)
      row = import.rows.find_by!(position: number)
      assert_select "#preview form[action=?]", import_row_path(import, row, position), { minimum: 1 }, position.inspect
      assert_select "#preview a[href=?]", edit_import_row_path(import, row, position), { count: 1 }, position.inspect
      assert_select "#preview form[action=?]", import_bulk_category_path(import, position), { count: 1 }, position.inspect
    end
  end

  test "a chosen category that no longer matches the row's sign stays selected, so it can be cleared" do
    import = create_import
    patch import_path(import), params: mapping
    import.rows.find_by!(position: 3).update!(category: categories(:food), correction: { "amount" => "3.5" })
    get import_path(import)
    assert_select "#preview tbody tr:nth-child(3) select" do
      assert_select "option[selected]", text: "Food (wrong type)"
      assert_select "option[value='']", text: "Use the rules"
    end
  end

  test "discarding cannot delete an import that was confirmed in the meantime" do
    import = create_import
    original = Import.instance_method(:lock!)
    Import.define_method(:lock!) do |*args|
      Import.where(id: id).update_all(confirmed_at: Time.current, purged_at: Time.current)
      original.bind_call(self, *args)
    end

    assert_no_difference("Import.count") { delete import_path(import) }
    assert_response :not_found
  ensure
    Import.remove_method(:lock!)
  end
  test "the preview marks already imported and recurring rows and offers to include them" do
    content = "Date,Description,Amount\n2026-03-02,Local Market,-45.30\n2026-03-10,Sports club,-19.99\n"
    first = create_import("Date,Description,Amount\n2026-03-02,Local Market,-45.30\n")
    patch import_path(first), params: mapping
    post import_confirmation_path(first), params: { digest: Import.find(first.id).preview.digest }
    recurring_entries(:gym).entries.create!(category: categories(:food), amount: 19.99, description: "Gym", date: Date.new(2026, 3, 10), recurring_on: Date.new(2026, 3, 10))

    import = create_import(content)
    patch import_path(import), params: mapping
    get import_path(import)

    assert_select "#preview_summary", text: /1 already imported · 1 maybe posted by a recurring entry/
    assert_select "#preview tbody tr:nth-child(1)", text: /Already imported/
    assert_select "#preview tbody tr:nth-child(2)", text: /Maybe posted by a recurring entry/
    assert_select "#preview tbody tr button", text: "Include anyway", count: 2
    assert_select "#preview tbody tr:nth-child(2) button[aria-label='Include anyway row 2']"

    import.rows.second.update!(included_flag: "duplicate")
    get import_path(import)
    assert_select "#preview tbody tr:nth-child(1)", text: /Already imported/
    assert_select "#preview tbody tr:nth-child(1) button[aria-label='Leave out row 1']", text: "Leave out"

    import.rows.second.update!(skipped: true)
    get import_path(import)
    assert_select "#preview tbody tr:nth-child(1) button[aria-label='Include row 1']", text: "Include"
  end
  test "an included row that still needs a category keeps saying why it was flagged" do
    recurring_entries(:gym).entries.create!(category: categories(:food), amount: 19.99, description: "Gym", date: Date.new(2026, 3, 10), recurring_on: Date.new(2026, 3, 10))
    import = create_import("Date,Description,Amount\n2026-03-10,Sports club,-19.99\n")
    patch import_path(import), params: mapping
    import.rows.second.update!(included_flag: "recurring")
    get import_path(import)

    assert_select "#preview tbody tr:nth-child(1)", text: /Needs a category.*Maybe posted by a recurring entry/m
  end

  test "a row like an entry typed in by hand says which one, escaped and cut, and offers to include it" do
    Entry.create!(category: categories(:food), amount: 19.99, description: "<b>Swimming</b> #{'x' * 100}", date: Date.new(2026, 3, 10))
    import = create_import("Date,Description,Amount\n2026-03-11,Sports club,-19.99\n")
    patch import_path(import), params: mapping
    get import_path(import)

    assert_select "#preview_summary", text: /1 maybe already recorded/
    assert_select "#preview tbody tr:nth-child(1)" do
      assert_select "td", text: /Maybe already recorded/
      assert_select "td", text: /<b>Swimming<\/b> x+\.\.\., 2026-03-10/
      assert_select "b", count: 0
      assert_select "button", text: "Include anyway"
    end
    assert_no_match "x" * 60, response.body

    import.rows.second.update!(included_flag: "recorded")
    get import_path(import)
    assert_select "#preview tbody tr:nth-child(1)", text: /Needs a category.*Maybe already recorded.*2026-03-10/m
    assert_select "#preview tbody tr:nth-child(1) button", text: "Leave out"
  end

  private
    # Forces something to happen in the middle of a request
    def after_calling(owner, name, action)
      original, hidden = owner.instance_method(name), owner.private_method_defined?(name)
      owner.define_method(name) { |*args| original.bind_call(self, *args).tap { action.call } }
      yield
    ensure
      owner.define_method(name, original)
      owner.send(:private, name) if hidden
    end
end
