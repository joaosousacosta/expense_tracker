require "test_helper"

class Statement::AmountParserTest < ActiveSupport::TestCase
  test "readable? agrees with parse in either format" do
    [ "12,50", "12.50", "1.234,56", "(1,234.56)", "12,50-", "-€5", "7", "1,000", "", "-", "x", "1x", "-5-", "1.2.3", "02/03/2026", nil ].each do |text|
      parsed = %i[eu us].any? { |format| Statement::AmountParser.parse(text, format: format) rescue false }
      assert_equal parsed, Statement::AmountParser.readable?(text), text.inspect
    end
  end

  def eu(text) = Statement::AmountParser.parse(text, format: :eu)
  def us(text) = Statement::AmountParser.parse(text, format: :us)

  test "reads European numbers" do
    {
      "12,50" => "12.5", "1.234,56" => "1234.56", "1.234.567,89" => "1234567.89", "1.234" => "1234",
      "1234" => "1234", "0,5" => "0.5", "-12,50" => "-12.5", "+12,50" => "12.5", "12,50-" => "-12.5",
      "(12,50)" => "-12.5", "12,50 €" => "12.5", "€ 12,50" => "12.5", "1 234,56" => "1234.56", "-€12,50" => "-12.5"
    }.each { |text, expected| assert_equal BigDecimal(expected), eu(text), text }
  end

  test "reads US numbers" do
    {
      "12.50" => "12.5", "1,234.56" => "1234.56", "1,234,567.89" => "1234567.89", "1,234" => "1234",
      "1234" => "1234", "-12.50" => "-12.5", "12.50-" => "-12.5", "(12.50)" => "-12.5",
      "$12.00" => "12", "$ -12.00" => "-12", "£1,250.00" => "1250", "USD 12.00" => "12"
    }.each { |text, expected| assert_equal BigDecimal(expected), us(text), text }
  end

  test "the same text means different things in each format" do
    assert_equal BigDecimal("1000"), eu("1.000")
    assert_equal BigDecimal("1000"), us("1,000")
    assert_equal BigDecimal("1.5"), eu("1,5")
    assert_equal BigDecimal("1.5"), us("1.5")
  end

  test "rejects text that is not a number in the European format" do
    [ "1,234.56", "12,50.00", "1,23,456", "1.2.3", "abc", "", "  ", "-", "()", "--12", "(-12)", "-12-", "12,", ",50", "1e5" ].each do |text|
      assert_raises(Statement::Error, text) { eu(text) }
    end
  end

  test "rejects text that is not a number in the US format" do
    [ "12,50", "1.234,56", "1,23,456", "1.2.3", "12.", ".50", "1e5", "" ].each do |text|
      assert_raises(Statement::Error, text) { us(text) }
    end
  end

  test "rejects more than two decimals" do
    assert_raises(Statement::Error) { eu("12,505") }
    assert_raises(Statement::Error) { us("12.505") }
  end

  test "rejects a missing or unknown format and non-strings" do
    assert_raises(Statement::Error) { Statement::AmountParser.parse("12,50", format: nil) }
    assert_raises(Statement::Error) { Statement::AmountParser.parse("12,50", format: :other) }
    assert_raises(Statement::Error) { Statement::AmountParser.parse(nil, format: :eu) }
  end

  test "errors never carry the cell's content" do
    error = assert_raises(Statement::Error) { eu("SECRET-AMOUNT") }
    assert_no_match "SECRET", error.message
  end

  test "guesses the format from unambiguous values" do
    assert_equal :eu, Statement::AmountParser.guess_format([ "1.234,56" ])
    assert_equal :us, Statement::AmountParser.guess_format([ "1,234.56" ])
    assert_equal :eu, Statement::AmountParser.guess_format([ "12,50" ])
    assert_equal :us, Statement::AmountParser.guess_format([ "12.50" ])
    assert_equal :eu, Statement::AmountParser.guess_format([ "1.234.567" ])
    assert_equal :us, Statement::AmountParser.guess_format([ "1,234,567" ])
    assert_equal :eu, Statement::AmountParser.guess_format([ "(12,50)", "12,50-", "€ 1.000,00" ])
  end

  test "one unambiguous value settles the ambiguous ones" do
    assert_equal :eu, Statement::AmountParser.guess_format([ "1.000", "2,5", "3.000" ])
    assert_equal :us, Statement::AmountParser.guess_format([ "1,000", "2.5", "3,000" ])
  end

  test "never guesses from a lone thousands-looking value" do
    assert_nil Statement::AmountParser.guess_format([ "1,000" ])
    assert_nil Statement::AmountParser.guess_format([ "1.000", "2.500" ])
    assert_nil Statement::AmountParser.guess_format([ "100", "2000" ])
    assert_nil Statement::AmountParser.guess_format([])
    assert_nil Statement::AmountParser.guess_format([ "", nil, "abc" ])
  end

  test "conflicting evidence is not guessed" do
    assert_nil Statement::AmountParser.guess_format([ "12,50", "12.50" ])
  end

  test "signed uses the sign of a single amount column" do
    assert_equal BigDecimal("-45.3"), Statement::AmountParser.signed(format: :eu, amount: "-45,30")
    assert_equal BigDecimal("1250"), Statement::AmountParser.signed(format: :us, amount: "1,250.00")
    assert_equal BigDecimal("-45.3"), Statement::AmountParser.signed(format: :us, amount: "(45.30)")
  end

  test "signed reads debit and credit columns" do
    assert_equal BigDecimal("-45.3"), Statement::AmountParser.signed(format: :eu, debit: "45,30", credit: "")
    assert_equal BigDecimal("-45.3"), Statement::AmountParser.signed(format: :eu, debit: "-45,30", credit: nil)
    assert_equal BigDecimal("1250"), Statement::AmountParser.signed(format: :eu, debit: "", credit: "1.250,00")
  end

  test "signed rejects a row with both or neither of debit and credit" do
    assert_raises(Statement::Error) { Statement::AmountParser.signed(format: :eu, debit: "1,00", credit: "2,00") }
    assert_raises(Statement::Error) { Statement::AmountParser.signed(format: :eu, debit: "", credit: " ") }
  end
end

class Statement::AmountParserHardeningTest < ActiveSupport::TestCase
  test "whitespace and currency words inside a number are not ignored" do
    [ "12 50", "1eur2", "1 2 3,4 5", "1 23,45", "12 €50" ].each do |text|
      assert_raises(Statement::Error, text) { Statement::AmountParser.parse(text, format: :eu) }
    end
  end

  test "a space or non-breaking space groups thousands" do
    assert_equal BigDecimal("1234.56"), Statement::AmountParser.parse("1 234,56", format: :eu)
    assert_equal BigDecimal("1234.56"), Statement::AmountParser.parse("1\u00A0234,56 €", format: :eu)
    assert_equal BigDecimal("1234.56"), Statement::AmountParser.parse("1\u202F234.56", format: :us)
  end

  test "currency around the number is still fine" do
    assert_equal BigDecimal("-12.5"), Statement::AmountParser.parse("-€ 12,50", format: :eu)
    assert_equal BigDecimal("-12.5"), Statement::AmountParser.parse("EUR (12,50)", format: :eu)
    assert_equal BigDecimal("12.5"), Statement::AmountParser.parse(" 12,50 EUR ", format: :eu)
  end

  test "text that is not valid UTF-8 is a Statement::Error, not another exception" do
    [ "1\xFF", "12\xFF".b ].each do |text|
      assert_raises(Statement::Error) { Statement::AmountParser.parse(text, format: :eu) }
      assert_nil Statement::AmountParser.guess_format([ text ])
    end
  end

  test "minus zero is zero" do
    assert_equal "0.0", Statement::AmountParser.parse("-0,00", format: :eu).to_s
    assert_equal "0.0", Statement::AmountParser.signed(format: :eu, debit: "0,00", credit: "").to_s
  end
end
