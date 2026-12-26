require "test_helper"

class Statement::TableTest < ActiveSupport::TestCase
  test "detects each delimiter" do
    { ";" => "a;b;c\n1;2;3\n", "," => "a,b,c\n1,2,3\n", "\t" => "a\tb\tc\n1\t2\t3\n" }.each do |delimiter, text|
      table = Statement::Table.parse(text)
      assert_equal delimiter, table.delimiter
      assert_equal %w[a b c], table.headers
      assert_equal [ %w[1 2 3] ], table.rows
    end
  end

  test "a delimiter inside quotes does not count" do
    table = Statement::Table.parse("date,description,amount\n2026-03-02,\"Coffee; Lisbon\",-3.50\n")
    assert_equal ",", table.delimiter
    assert_equal "Coffee; Lisbon", table.rows.first[1]
  end

  test "skips the preamble before the header row" do
    table = Statement::Table.parse("Statement\nOwner;Test\nDate;Text;Amount\n01/03/2026;Shop;5,00\n02/03/2026;Bar;6,00\n")
    assert_equal %w[Date Text Amount], table.headers
    assert_equal 2, table.rows.size
    assert_equal 2, table.header_row
  end

  test "the first possible header row is where every line starts having the same number of columns" do
    assert_equal 0, Statement::Table.first_header_row([ %w[a b], %w[1 2] ])
    assert_equal 3, Statement::Table.first_header_row([ %w[x], %w[a b], %w[x], %w[a b], %w[1 2] ])

    records = [ %w[Info], %w[Date Text Amount], %w[1 2 3], %w[4 5 6] ]
    accepted = records.each_index.select { |row| Statement::Table.from_records(records, delimiter: ",", header_row: row) rescue false }
    assert_equal accepted.first, Statement::Table.first_header_row(records)
  end

  test "the header row can be chosen by hand" do
    text = "Period;01/03/2026;31/03/2026\nDate;Text;Amount\n01/03/2026;Shop;5,00\n"
    assert_equal %w[Period 01/03/2026 31/03/2026], Statement::Table.parse(text).headers
    table = Statement::Table.parse(text, header_row: 1)
    assert_equal %w[Date Text Amount], table.headers
    assert_equal 1, table.rows.size
  end

  test "ignores blank lines, trims cells and reads CRLF" do
    table = Statement::Table.parse("a ; b\r\n\r\n 1 ; 2 \r\n")
    assert_equal %w[a b], table.headers
    assert_equal [ %w[1 2] ], table.rows
  end

  test "empty cells are empty strings" do
    assert_equal [ [ "1", "", "3" ] ], Statement::Table.parse("a;b;c\n1;;3\n").rows
  end

  test "a row with the wrong number of columns is an error" do
    assert_raises(Statement::Error) { Statement::Table.parse("a;b;c\n1;2;3\n4;5\n") }
  end

  test "text without columns is an error" do
    assert_raises(Statement::Error) { Statement::Table.parse("") }
    assert_raises(Statement::Error) { Statement::Table.parse("just one column\nanother\n") }
  end

  test "malformed quoting is an error" do
    assert_raises(Statement::Error) { Statement::Table.parse("a;b\n\"1;2\n") }
  end

  test "an unknown header row is an error" do
    assert_raises(Statement::Error) { Statement::Table.parse("a;b\n1;2\n", header_row: 5) }
    assert_raises(Statement::Error) { Statement::Table.parse("a;b\n1;2\n", header_row: -1) }
  end

  test "errors never carry the statement's content" do
    secret = "SECRET-DESCRIPTION"
    [ "a;b;c\n#{secret};2\n", "a;b\n\"#{secret};2\n" ].each do |text|
      error = assert_raises(Statement::Error) { Statement::Table.parse(text) }
      assert_no_match secret, error.message
      assert_nil error.cause
    end
  end
end

# Which lines are the data, when they are not the most common ones
class Statement::TableDataTest < ActiveSupport::TestCase
  HEADER = "Date;Text;Amount\n"
  SHOP = "02/03/2026;Shop;5,00\n"
  BAR = "03/03/2026;Bar;6,50\n"
  INTRODUCTION = "Bank;X\nOwner;Y\nAccount;123456\nBranch;W\n"

  def parse(text) = Statement::Table.parse(text)

  def assert_refused(text)
    assert_raises(Statement::Error) { parse(text) }
  end

  test "a short statement is found below a longer introduction" do
    { "two columns" => INTRODUCTION, "one column" => "Bank\nOwner\nIBAN\nBranch\n",
      "commas" => "Street A, 1\nLisbon, PT\nPhone, 1\nNote, x\n" }.each do |name, introduction|
      table = parse(introduction + HEADER + SHOP + BAR)
      assert_equal ";", table.delimiter, name
      assert_equal %w[Date Text Amount], table.headers, name
      assert_equal 4, table.header_row, name
      assert_equal %w[Shop Bar], table.rows.map(&:second), name
    end
  end

  test "one row of data is enough, with a debit and a credit column too" do
    assert_equal [ %w[02/03/2026 Shop 5,00] ], parse(INTRODUCTION + HEADER + SHOP).rows
    assert_equal [ [ "02/03/2026", "Shop", "5,00", "" ] ], parse(INTRODUCTION + "Date;Text;Debit;Credit\n02/03/2026;Shop;5,00;\n").rows
    assert_equal 1, parse("Bank,X\nOwner,Y\nIBAN,Z\nDate,Text,Amount\n2026-03-02,Shop,\"1,250.00\"\n").rows.size
  end

  test "totals at the end are refused, however many they are" do
    assert_refused HEADER + SHOP + BAR + "Total;11,50\n"
    assert_refused HEADER + SHOP + BAR + "Debits;11,50\nCredits;0,00\n"
    assert_refused HEADER + SHOP + "Debits;5,00\nCredits;0,00\nBalance;9,00\n"
    assert_refused HEADER + SHOP + BAR + "Closing;31/03/2026\nAvailable;31/03/2026\n"
    assert_refused HEADER + SHOP + BAR + "Balance;Date;Currency;Amount\nClosing;31/03/2026;EUR;900,00\n"
  end

  test "totals as wide as the data are rows" do
    assert_equal 3, parse(HEADER + SHOP + BAR + "Total;;11,50\n").rows.size
  end

  test "a bad line in the middle doesn't hide the rows above it" do
    assert_refused HEADER + SHOP + BAR + "broken;1\npending;Shop;5,00\n" + SHOP + BAR
  end

  test "a long introduction with no header below it is refused, instead of taking the first row as the header" do
    assert_refused INTRODUCTION + SHOP + BAR
  end

  test "a long introduction with a date and an amount in one line is refused" do
    assert_refused INTRODUCTION + "Opening;01/03/2026;;900,00\n" + HEADER + SHOP + BAR
    assert_refused INTRODUCTION + "01/03/2026;900,00\n" + HEADER + SHOP
  end

  test "an opening balance in a short introduction is still skipped" do
    assert_equal 3, parse("Opening;01/03/2026;;900,00\n" + HEADER + SHOP + BAR + SHOP).rows.size
  end

  test "rows whose date can't be read are still rows, so they are found and never dropped" do
    [ "02/03/26", "02/03/2026 10:11", "2026-03-02T10:11:00Z" ].each do |date|
      row = "#{date};Shop;5,00\n"
      assert_equal 2, parse(INTRODUCTION + HEADER + row + row).rows.size, date
      assert_equal 2, parse("Opening;01/03/2026;;900,00\n" + HEADER + row + row).rows.size, date
      assert_refused HEADER + row * 3 + "Balance;Date;Currency;Amount\nClosing;31/03/2026;EUR;900,00\n"
    end
  end

  test "rows without a date are not dropped, nor taken as the header" do
    pending = "Pending;Shop;5,00\n"
    assert_refused HEADER + pending + "Booked;x\n" + HEADER + BAR
    assert_refused INTRODUCTION + pending + BAR
    assert_refused INTRODUCTION + ";Shop;5,00\n" + BAR
    assert_refused INTRODUCTION + "5,00;Shop;\n6,50;Bar;03/03/2026\n"
    assert_refused HEADER + ";Shop;5,00\n" * 5 + "Balance;Date;Currency;Amount\nClosing;31/03/2026;EUR;900,00\n"
    assert_refused "Date;Text;Amount;Note\n" + ";Shop;5,00;\n" * 3 + HEADER + BAR
    assert_refused HEADER + pending * 5 + "Balance;Date;Currency;Amount\nClosing;31/03/2026;EUR;900,00\n"
    assert_refused "State;Text;Amount;Balance\n" + "Pending;Shop;5,00;10,00\n" * 3 + HEADER + BAR
    assert_equal 2, parse(INTRODUCTION + HEADER + pending + BAR).rows.size
  end

  test "text that isn't a date and an amount says nothing about the rows" do
    assert_refused INTRODUCTION + HEADER + "yesterday;Shop;5,00\n"
    assert_refused INTRODUCTION + HEADER + "02/03/2026;Shop;five\n"
  end

  test "a date between commas in a description doesn't change the delimiter" do
    assert_equal ";", parse(HEADER + "02/03/26;Ref, 01/03/2026, 5;-5,25\n").delimiter
  end

  test "a header row chosen by hand is never replaced" do
    text = INTRODUCTION + HEADER + SHOP + BAR
    assert_raises(Statement::Error) { Statement::Table.parse(text, header_row: 0) }
    assert_equal %w[02/03/2026 Shop 5,00], Statement::Table.parse(text, header_row: 5).headers
  end

  test "an introduction padded with empty cells is not taken for rows" do
    assert_equal 1, parse("Bank;X;;;\nOwner;Y;;;\nAccount;123456;;;\nBranch;W;;;\n" + HEADER + SHOP).rows.size
  end

  test "lines too wide to be imported are not searched" do
    original = Statement::AmountParser.method(:readable?)
    Statement::AmountParser.define_singleton_method(:readable?) { |*| raise "searched a line that is too wide" }
    wide = "02/03/2026#{";1" * 30}\n"
    assert_equal 31, parse(wide * 2).headers.size
    assert_refused "a;b\n" + wide + "c;d\n"
  ensure
    Statement::AmountParser.define_singleton_method(:readable?, original)
  end

  test "a huge cell isn't read as an amount" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    parse(HEADER + "02/03/2026;x" + " " * 990_000 + "y;5,00\n")
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1
  end

  test "hostile cells don't make the search slow" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    parse("#{([ "02/03/2026" ] * 45).join(";")}\n" * 1999)
    parse("02/03/2026#{";1x" * 29}\n" * 1999)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 10
  end
end

class Statement::TableInputTest < ActiveSupport::TestCase
  test "only text that went through the decoder is accepted" do
    [ nil, 5, "a;b\n\xFF;2".b, "a;b\n\xFF;2", "a;b\n1;2\0\n" ].each do |input|
      assert_raises(Statement::Error, input.inspect) { Statement::Table.parse(input) }
    end
  end
end

class Statement::TableRecordsTest < ActiveSupport::TestCase
  RECORDS = [ %w[Period 01/03 31/03], %w[Date Text Amount], %w[01/03 Shop 5,00], %w[02/03 Bar 6,00] ].freeze

  test "parse keeps every record, preamble included" do
    table = Statement::Table.parse("Period;01/03;31/03\nDate;Text;Amount\n01/03;Shop;5,00\n02/03;Bar;6,00\n")
    assert_equal RECORDS, table.records
  end

  test "from_records picks the header row again without the text" do
    table = Statement::Table.from_records(RECORDS, header_row: 1, delimiter: ";")
    assert_equal %w[Date Text Amount], table.headers
    assert_equal 2, table.rows.size
    assert_equal ";", table.delimiter
    assert_equal RECORDS, table.records
  end

  test "from_records applies the same checks as parse" do
    assert_raises(Statement::Error) { Statement::Table.from_records([ %w[a b c], %w[1 2] ], header_row: 0, delimiter: ";") }
    assert_raises(Statement::Error) { Statement::Table.from_records([], delimiter: ";") }
    assert_raises(Statement::Error) { Statement::Table.from_records(RECORDS, header_row: 9, delimiter: ";") }
    assert_raises(Statement::Error) { Statement::Table.from_records([ %w[only] ], header_row: 0, delimiter: ";") }
  end
end
