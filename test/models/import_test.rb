require "test_helper"

class ImportTest < ActiveSupport::TestCase
  setup { @user = users(:one) }

  def upload(content, user: @user) = Import.from_upload(user, uploaded(content))

  def reason(content, user: @user)
    message = nil
    assert_no_difference [ "Import.count", "ImportRow.count" ] do
      message = assert_raises(Statement::Error) { upload(content, user: user) }.message
    end
    message
  end

  def mapped_import(user: @user, content: statement_fixture("utf8_bom_signed.csv"), **mapping)
    import = upload(content, user: user)
    assert import.update_mapping({ number_format: "us", date_column: 0, description_column: 1, amount_column: 2 }.merge(mapping)), import.errors.full_messages.inspect
    import
  end

  test "an upload keeps every record, the header and what the headers suggest" do
    import = upload(statement_fixture("latin1_semicolon_debit_credit.csv"))

    assert_equal @user, import.user
    assert_equal ";", import.delimiter
    assert_equal 3, import.header_row
    assert_equal [ "Data", "Descrição", "Débito", "Crédito", "Saldo" ], import.headers
    assert_equal 3, import.row_count
    assert_equal 7, import.rows.count
    assert_equal({ "date_column" => 0, "description_column" => 1, "debit_column" => 2, "credit_column" => 3 },
                 import.attributes.slice("date_column", "description_column", "debit_column", "credit_column"))
    assert_nil import.number_format
    assert_nil import.mapped_at
    assert_nil import.amount_column
    assert_equal 3, import.table.rows.size
  end

  test "the statement never reaches the database in the clear" do
    import = upload(statement_fixture("utf8_bom_signed.csv"))
    raw = ActiveRecord::Base.connection.select_values("SELECT cells FROM import_rows") +
          ActiveRecord::Base.connection.select_values("SELECT headers FROM imports")
    assert_not_empty raw
    raw.each { |value| assert_no_match(/Coffee|Salary|Description/, value) }
    assert_equal [ "2026-03-02", "Coffee, Lisbon", "-3.50" ], import.rows.order(:position).second.cells
  end

  test "inspecting records hides the cells and headers" do
    import = upload(statement_fixture("utf8_bom_signed.csv"))
    assert_no_match(/Coffee|Description/, import.rows.first.inspect + import.rows.second.inspect + import.inspect)
    assert_match "[FILTERED]", import.rows.first.inspect
  end

  test "the signature depends on the headers only, and is not the headers" do
    first = upload("Date,Description,Amount\n2026-03-02,A,1.00\n")
    again = upload("date , DESCRIPTION,amount\n2026-04-02,B,2.00\n")
    other = upload("Date,Text,Amount\n2026-03-02,A,1.00\n")
    assert_equal first.signature, again.signature
    assert_not_equal first.signature, other.signature
    assert_match(/\A\h{64}\z/, first.signature)
  end

  test "limits: size, lines, NUL bytes and what is not an upload" do
    assert_equal "The file is larger than 1 MB.", reason("a,b\n" + ("x" * Import::MAX_BYTES))
    assert_match "2000 lines", reason("a,b\n" * 2001)
    assert_match "2000 lines", reason("a,b\r" * 2001)
    assert_match "2000 lines", reason("a,b\r\n" * 2001)
    assert_match "NUL", reason("a,b\n1,\0\n")
    [ nil, "text", { "a" => "b" }, [ "a" ], 5 ].each do |value|
      assert_raises(Statement::Error) { Import.from_upload(@user, value) }
    end
  end

  test "mixed line endings are all counted" do
    assert_match "2000 lines", reason("a,b\n" * 1001 + "a,b\r" * 1001)
    assert_match "2000 lines", reason("a,b\r\n" * 1001 + "a,b\r" * 1001)
  end

  test "30 columns are accepted, 31 are not" do
    header = (1..30).to_a.join(",")
    assert_equal 1, upload("#{header}\n#{header}\n").row_count
  end

  test "a flood of byte order marks, a huge cell and a huge blank amount are handled quickly" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_raises(Statement::Error) { upload("\xEF\xBB\xBF".b * 300_000) }
    upload("a,b\n" + "x" * 900_000 + ",y\n")
    import = upload("Date,Description,Amount\n2026-03-02,A,\"" + "\u00A0" * 300_000 + "x\"\n")
    assert import.update_mapping(number_format: "us", date_column: 0, description_column: 1, amount_column: 2)
    assert_equal :error, Import::Preview.new(import, rules: [], categories: []).rows.first.status
    spaced = upload("Date,Description,Amount\n2026-03-02,a" + " " * 900_000 + "b,-1.00\n")
    assert spaced.update_mapping(number_format: "us", date_column: 0, description_column: 1, amount_column: 2)
    assert_equal :error, Import::Preview.new(spaced, rules: [], categories: []).rows.first.status
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 10
  end

  test "labels with ampersands and tags are escaped once" do
    import = upload("A&B,<i>x</i>\n1,2\n")
    assert_equal [ "A&B", "<i>x</i>" ], import.headers
  end

  test "exactly 2000 lines are accepted" do
    import = upload("a,b\n" + ("1,2\n" * 1999))
    assert_equal 1999, import.row_count
    assert_equal 2000, import.rows.count
  end

  test "the line limit is checked before the CSV is parsed" do
    original = Statement::Table.method(:parse)
    Statement::Table.define_singleton_method(:parse) { |*| raise "parsed a file with too many lines" }
    reason("a,b\n" * 2001)
  ensure
    Statement::Table.define_singleton_method(:parse, original)
  end

  test "a short statement below a long introduction keeps every record" do
    import = upload("Bank;X\nOwner;Y\nIBAN;Z\nBranch;W\nDate;Text;Amount\n02/03/2026;Shop;-5,00\n")
    assert_equal [ 4, 1, 6 ], [ import.header_row, import.row_count, import.rows.count ]
    assert_equal ";", import.delimiter
  end

  test "too many columns, bad CSV and bad widths are refused with fixed messages" do
    assert_match "columns", reason((1..31).to_a.join(",") + "\n" + (1..31).to_a.join(",") + "\n")
    secret = "SECRET-DESCRIPTION"
    [ "a,b,c\n#{secret},2\n", "a,b\n\"#{secret},2\n", "\xFF\xFE#{secret}".b ].each do |content|
      assert_no_match secret, reason(content)
    end
  end

  test "at most three live imports per user, and other users do not count" do
    3.times { upload("a,b\n1,2\n") }
    assert_match "earlier import", reason("a,b\n1,2\n")
    assert_difference("Import.count", 1) { upload("a,b\n1,2\n", user: users(:two)) }
  end

  test "expired and purged imports do not count towards the cap" do
    old = upload("a,b\n1,2\n")
    old.update_columns(created_at: 25.hours.ago)
    2.times { upload("a,b\n1,2\n") }
    assert_difference("Import.count", 1) { upload("a,b\n1,2\n") }
    assert_not_includes @user.imports.live, old
  end

  test "live means not purged and under 24 hours old" do
    fresh, old = upload("a,b\n1,2\n"), upload("a,b\n1,2\n")
    old.update_columns(created_at: 24.hours.ago - 1.minute)
    assert_equal [ fresh ], @user.imports.live.to_a
  end

  test "a new import copies the mapping of the last mapped one with the same headers" do
    mapped_import(date_column: 0, description_column: 1, amount_column: 2)
    again = upload("Amount,Date,Description\n1.00,2026-03-02,A\n")
    assert_nil again.number_format, "different headers do not copy"

    copy = upload(statement_fixture("utf8_bom_signed.csv"))
    assert_equal "us", copy.number_format
    assert_equal [ 0, 1, 2 ], [ copy.date_column, copy.description_column, copy.amount_column ]
    assert_nil copy.mapped_at, "a copy still has to be confirmed by the user"
  end

  test "a mapping is never copied from another user" do
    mapped_import(user: users(:two))
    assert_nil upload(statement_fixture("utf8_bom_signed.csv")).number_format
  end

  test "an unmapped import's guess is not copied" do
    upload(statement_fixture("utf8_bom_signed.csv"))
    assert_nil upload(statement_fixture("utf8_bom_signed.csv")).number_format
  end

  test "a mapping survives the purge, the rows do not" do
    import = mapped_import
    import.purge!
    import.reload
    assert_not_nil import.purged_at
    assert_nil import.headers
    assert_equal 0, import.rows.count
    assert_equal "us", upload(statement_fixture("utf8_bom_signed.csv")).number_format
  end

  test "purging an import that was never mapped removes it" do
    import = upload("a,b\n1,2\n")
    assert_difference("Import.count", -1) { import.purge! }
    assert_equal 0, ImportRow.where(import_id: import.id).count
  end

  test "purge_stale purges what is older than 24 hours and prunes old skeletons" do
    fresh = mapped_import
    stale = mapped_import
    stale.update_columns(created_at: 25.hours.ago)
    Import.purge_stale
    assert_nil fresh.reload.purged_at
    assert_not_nil stale.reload.purged_at

    22.times { |i| @user.imports.create!(signature: "x", mapped_at: Time.current, purged_at: Time.current, created_at: (i + 30).hours.ago, row_count: 0) }
    Import.purge_stale
    assert_equal Import::MAX_SKELETONS, @user.imports.where.not(purged_at: nil).count
    assert Import.exists?(stale.id), "the newest skeletons are kept"
  end

  test "discarding deletes the import and its rows" do
    import = upload("a,b\n1,2\n")
    assert_difference("ImportRow.count", -2) { import.destroy! }
  end

  test "deleting a user deletes their imports" do
    upload("a,b\n1,2\n")
    assert_difference("Import.count", -1) { @user.destroy! }
  end

  test "update_mapping accepts a single amount column or debit and credit" do
    import = upload(statement_fixture("latin1_semicolon_debit_credit.csv"))
    assert import.update_mapping(number_format: "eu", date_column: 0, description_column: 1, amount_column: nil, debit_column: 2, credit_column: 3)
    assert_not_nil import.reload.mapped_at
  end

  test "update_mapping rejects bad mappings with fixed messages and leaves it unmapped" do
    import = upload(statement_fixture("utf8_bom_signed.csv"))
    good = { number_format: "us", date_column: 0, description_column: 1, amount_column: 2 }
    [
      { number_format: nil }, { number_format: "xx" },
      { date_column: nil }, { date_column: 3 }, { date_column: -1 }, { date_column: "abc" }, { description_column: 99 },
      { description_column: 0 }, { amount_column: 0 },
      { amount_column: nil }, { debit_column: 1 }, { amount_column: 2, debit_column: 1 },
      { amount_column: nil, debit_column: 2, credit_column: 2 }
    ].each do |change|
      assert_not import.update_mapping(good.merge(change)), "accepted #{change}"
      assert_nil import.reload.mapped_at
      assert_nil import.mapped_at, change.inspect
    end
  end

  test "changing the header row re-reads the stored rows" do
    import = upload("Period,x,y\nDate,Description,Amount\n2026-03-02,A,1.00\n")
    assert_equal 0, import.header_row

    assert import.change_header_row(1)
    assert_equal 1, import.header_row
    assert_equal %w[Date Description Amount], import.headers
    assert_equal 1, import.row_count
    assert_equal 0, import.date_column
    assert_nil import.mapped_at
    assert_equal import.signature, Import.signature_for(%w[Date Description Amount])
  end

  test "a file with nothing below its header is refused" do
    [ "Date,Description,Amount\n", "a,b\n1,2,3\n", "Info\nMore,info\nDate,Description,Amount\n" ].each do |content|
      assert_equal "The statement has no rows below the header.", reason(content), content.inspect
    end
  end

  test "an impossible header row is refused and nothing changes" do
    import = upload("Date,Description,Amount\n2026-03-02,A,1.00\n")
    [ 9, -1, "1" ].each { |row| assert_not import.change_header_row(row), row.inspect }
    assert_equal 0, import.reload.header_row
  end

  test "nothing is written to entries" do
    assert_no_difference("Entry.count") { mapped_import }
  end
  test "changing the mapping or the header row clears the choices made on rows, saving it again does not" do
    import = mapped_import
    choose = -> { Import.find(import.id).rows[1].update!(category: categories(:food), skipped: true, correction: { "amount" => "-9.00" }) }
    state = -> { Import.find(import.id).rows[1].then { [ _1.category_id, _1.skipped, _1.correction ] } }
    chosen = [ categories(:food).id, true, { "amount" => "-9.00" } ]

    choose.()
    assert Import.find(import.id).update_mapping(number_format: "us", date_column: "0", description_column: "1", amount_column: "2")
    assert_equal chosen, state.()

    assert Import.find(import.id).update_mapping(number_format: "eu", date_column: 0, description_column: 1, amount_column: 2)
    assert_equal [ nil, false, nil ], state.()

    choose.()
    assert Import.find(import.id).change_header_row(1)
    assert_equal [ nil, false, nil ], state.()
  end
end
