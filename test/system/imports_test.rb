require "application_system_test_case"

class ImportsTest < ApplicationSystemTestCase
  setup do
    sign_in_through_form(users(:one))
    click_on "Import"
  end

  def upload_fixture(name)
    click_on "Upload a statement"
    attach_file "CSV file", file_fixture("statements/#{name}").to_s
    click_on "Upload"
    assert_selector "h1", text: "Check the columns"
  end

  test "upload, check the columns and see the preview" do
    upload_fixture "utf8_bom_signed.csv"
    assert_equal "Date", find_field("Date").find("option[selected]").text
    assert_equal "1,234.56 (dot for decimals)", find_field("Number format").find("option[selected]").text

    click_on "Show preview"

    assert_text "Mapping saved."
    assert_selector "#preview tbody tr", count: 3
    assert_text "=1+1 promo"
    assert_selector "#preview_summary", text: "3 need a category"
    assert_equal 0, Entry.where(description: "Coffee, Lisbon").count
  end

  test "a debit and credit file with a preamble is guessed from its headers" do
    upload_fixture "latin1_semicolon_debit_credit.csv"
    assert_equal "Débito", find_field("Debit (money out)").find("option[selected]").text
    assert_equal "1.234,56 (comma for decimals)", find_field("Number format").find("option[selected]").text
  end

  test "the header row can be chosen by hand when the preamble fools the guess" do
    with_csv("Period,x,y\nDate,Description,Amount\n2026-03-02,Coffee,-3.50\n") do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
      assert_selector "h1", text: "Check the columns"

      select "Row 2: Date, Description, Amount", from: "Header row"
      click_on "Show preview"

      assert_text "Header row changed"
      assert_equal "Date", find_field("Date").find("option[selected]").text
    end
  end

  test "a statement with a long introduction can be mapped" do
    with_csv((1..12).map { "Info #{_1}\n" }.join + "Date,Description,Amount\n" + "2026-03-02,Coffee,-3.50\n" * 15) do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
      assert_equal "Row 13: Date, Description, Amount", find_field("Header row").find("option[selected]").text

      select "1,234.56 (dot for decimals)", from: "Number format"
      click_on "Show preview"

      assert_text "Mapping saved."
      assert_selector "#preview tbody tr", count: 15
    end
  end

  test "a short statement below a longer introduction can be mapped" do
    with_csv("Bank;Example\nOwner;Test\nBranch;Lisbon\nCurrency;EUR\nDate;Description;Amount\n02/03/2026;Coffee;-3,50\n03/03/2026;Lunch;-9,00\n") do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
      assert_equal "Row 5: Date, Description, Amount", find_field("Header row").find("option[selected]").text

      click_on "Show preview"

      assert_text "Mapping saved."
      assert_selector "#preview tbody tr", count: 2
      assert_selector "#preview tbody tr", text: "Coffee"
    end
  end

  test "a message in the preview goes into a region that was already on the page" do
    upload_fixture "tab_us_numbers.csv"
    execute_script("document.querySelector('#flash[role=status]').alreadyThere = true")

    click_on "Show preview"

    assert_selector "#flash[role=status] #notice", text: "Mapping saved."
    assert evaluate_script("document.querySelector('#flash').alreadyThere")
  end

  test "a refused file explains why and keeps nothing" do
    with_csv("a,b,c\n1,2\n") do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
      assert_selector "#alert", text: "A row has the wrong number of columns."
    end
    assert_equal 0, users(:one).imports.count
  end

  test "discarding asks first and deletes the import" do
    upload_fixture "tab_us_numbers.csv"
    click_on "All imports"
    import = users(:one).imports.last

    within("#import_#{import.id}") { click_on "Discard" }
    within "dialog[open]" do
      assert_text "Discard this import?"
      assert_no_text "Grocery"
      click_on "Delete"
    end

    assert_text "Import discarded."
    assert_no_selector "#import_#{import.id}"
    assert_equal 0, users(:one).imports.count
  end

  test "choose, skip, correct and apply a category to the rest, then add the entries" do
    food = categories(:food)
    with_csv("Date,Description,Amount\n2026-03-02,Coffee,-3.50\n2026-03-03,Bus,-2.00\n2026-03-04,Broken,abc\n2026-03-05,Twice,-9.00\n") do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
      select "1,234.56 (dot for decimals)", from: "Number format"
      click_on "Show preview"
      assert_selector "#preview_summary", text: "0 ready · 3 need a category · 1 with errors"

      find("select[aria-label='Category for row 1']").select("Food")
      assert_selector "#preview_summary", text: "1 ready"

      within("#preview tbody tr:nth-child(4)") { click_on "Skip" }
      assert_selector "#preview_summary", text: "1 skipped"

      within("#preview tbody tr:nth-child(3)") { click_on "Edit" }
      fill_in "Amount", with: "-4,20"
      click_on "Save correction"
      assert_selector "#preview_summary", text: "2 need a category"

      select food.name, from: "Category for the rows without one"
      click_on "Apply to all uncategorised"
      assert_text "Category applied to 2 rows."
      assert_selector "#preview_summary", text: "3 ready"

      click_on "Add 3 entries"
      assert_text "3 entries added."
    end

    assert_equal [ BigDecimal("2"), BigDecimal("3.5"), BigDecimal("4.2") ], food.entries.where(description: %w[Coffee Bus Broken]).map(&:amount).sort
    assert_not Entry.exists?(description: "Twice")
  end

  test "a statement uploaded again is flagged, and one row can still be added by hand" do
    content = "Date,Description,Amount\n2026-03-02,Coffee,-3.50\n2026-03-03,Bus,-2.00\n"
    with_csv(content) do |path|
      2.times do |time|
        click_on "Import" if time == 1
        click_on "Upload a statement"
        attach_file "CSV file", path
        click_on "Upload"
        select "1,234.56 (dot for decimals)", from: "Number format" if time == 0
        click_on "Show preview"
        next if time == 1

        assert_selector "#preview_summary", text: "2 need a category"
        select categories(:food).name, from: "Category for the rows without one"
        click_on "Apply to all uncategorised"
        click_on "Add 2 entries"
        assert_text "2 entries added."
      end

      assert_selector "#preview_summary", text: "2 already imported"
      within("#preview tbody tr:nth-child(1)") { click_on "Include anyway" }
      within("#preview tbody tr:nth-child(1)") do
        assert_button "Leave out"
        find("select").select("Food")
      end
      click_on "Add 1 entry"
      assert_text "1 entry added."
    end

    assert_equal 2, Entry.where(description: "Coffee").count
    assert_equal 1, Entry.where(description: "Bus").count
  end

  test "a purchase typed in by hand is left out, and can be included" do
    Entry.create!(category: categories(:food), amount: 3.5, description: "Coffee with Ana", date: Date.new(2026, 3, 1))
    with_csv("Date,Description,Amount\n2026-03-02,CAFE CENTRAL,-3.50\n2026-03-09,CAFE CENTRAL,-3.50\n") do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
      select "1,234.56 (dot for decimals)", from: "Number format"
      click_on "Show preview"

      assert_selector "#preview_summary", text: "1 need a category · 0 with errors · 0 skipped · 1 maybe already recorded"
      within("#preview tbody tr:nth-child(1)") do
        assert_text "Coffee with Ana, 2026-03-01"
        click_on "Include anyway"
        assert_button "Leave out"
      end
      select categories(:food).name, from: "Category for the rows without one"
      click_on "Apply to all uncategorised"
      click_on "Add 2 entries"
      assert_text "2 entries added."
    end

    assert_equal 2, Entry.where(description: "CAFE CENTRAL").count
  end

  test "a change to a row keeps the scroll and the hint, after Previous page and when the last page empties" do
    with_csv("Date,Description,Amount\n" + (1..101).map { |i| "2026-03-02,Kiosk #{i},-1.00\n" }.join) do |path|
      click_on "Upload a statement"
      attach_file "CSV file", path
      click_on "Upload"
    end
    click_on "Show preview"
    click_on "Next page"
    assert_text "page 2 of 2"
    click_on "Previous page"
    assert_text "page 1 of 2"
    assert_keeps_position { skip_row 60 }

    find("button[aria-label='Include row 60']").click
    assert_selector "button[aria-label='Skip row 60']"
    click_on "Only rows with problems"
    assert_text "Show all rows"
    click_on "Next page"
    assert_text "page 2 of 2"
    skip_row 101
    assert_text "showing 100 of 100"
    assert_keeps_position { skip_row 60 }
  end

  private
    def skip_row(number)
      find("button[aria-label='Skip row #{number}']").click
      assert_no_selector "button[aria-label='Skip row #{number}']"
    end

    # With the hint open and a row in the middle of the table on screen
    def assert_keeps_position
      find("summary[aria-label='Help: Preview']").click unless has_selector?("#hint_preview", wait: 0)
      scroll_to find("#preview tbody tr:nth-child(60)"), align: :center
      before = evaluate_script("scrollY")
      assert_operator before, :>, 500

      yield
      assert_selector "#hint_preview"
      assert_in_delta before, evaluate_script("scrollY"), 200
    end

    def with_csv(content)
      Tempfile.create([ "statement", ".csv" ]) do |file|
        file.write(content)
        file.flush
        yield file.path
      end
    end
end
