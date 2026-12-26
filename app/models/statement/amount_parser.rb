module Statement
  # Amounts are read with an explicit number format per file (:eu "1.234,56" or :us "1,234.56"). A lone "1,000"
  # or "1.000" says nothing about the format, so it is never guessed.
  class AmountParser
    FORMATS = { eu: { thousands: ".", decimal: "," }, us: { thousands: ",", decimal: "." } }.freeze
    BLANK = "\\s\u00A0\u202F"
    # Currency and spaces are dropped only around the number, never inside it.
    EDGE_NOISE = /\A(?:[€$£#{BLANK}]|EUR|USD|GBP)+|(?:[€$£#{BLANK}]|EUR|USD|GBP)+\z/i
    # A space (or non-breaking space) also groups thousands, but only in groups of three digits.
    PATTERNS = FORMATS.transform_values do |separators|
      thousands, decimal = Regexp.escape(separators[:thousands]), Regexp.escape(separators[:decimal])
      /\A(?:\d{1,3}(?:[#{thousands}#{BLANK}]\d{3})+|\d+)(?:#{decimal}\d{1,2})?\z/
    end.freeze

    def self.parse(text, format:)
      raise Error, "The number format is not set." unless FORMATS.key?(format)

      negative, body = split(text)
      raise Error, "Unrecognised amount." unless PATTERNS.fetch(format).match?(body)

      separators = FORMATS.fetch(format)
      value = BigDecimal(body.gsub(/[#{Regexp.escape(separators[:thousands])}#{BLANK}]/, "").tr(separators[:decimal], "."))
      negative && value.nonzero? ? -value : value
    end

    # Whether any format reads it, without raising for each cell that isn't an amount
    def self.readable?(text)
      _, body = split(text)
      PATTERNS.each_value.any? { |pattern| pattern.match?(body) }
    rescue Error
      false
    end

    # Which format the values prove, or nil when they prove none or contradict each other.
    def self.guess_format(values)
      proofs = Array(values).filter_map { |value| proof(value) }.uniq
      proofs.first if proofs.one?
    end

    # One signed column, or a debit column and a credit column (exactly one of them filled per row).
    def self.signed(format:, amount: nil, debit: nil, credit: nil)
      return parse(amount, format: format) if amount.present?
      raise Error, "Unrecognised amount." if debit.present? == credit.present?
      return parse(credit, format: format).abs if credit.present?

      value = parse(debit, format: format).abs
      value.zero? ? value : -value
    end

    # [negative?, digits and separators] from "(12,50)", "12,50-", "-€12,50", "+12,50".
    def self.split(text)
      raise Error, "Unrecognised amount." unless Statement.text?(text)

      text = text.gsub(EDGE_NOISE, "")
      if text.start_with?("(") && text.end_with?(")")
        [ true, text[1..-2].gsub(EDGE_NOISE, "") ]
      else
        leading = text.start_with?("-", "+", "\u2212")
        trailing = text.end_with?("-")
        raise Error, "Unrecognised amount." if leading && trailing

        body = text.sub(/\A[-+\u2212]/, "").chomp("-").gsub(EDGE_NOISE, "")
        [ text.start_with?("-", "\u2212") || trailing, body ]
      end
    end
    private_class_method :split

    def self.proof(value)
      _, body = split(value)
      return if lone_group?(body)

      matching = PATTERNS.select { |_, pattern| pattern.match?(body) }.keys
      matching.first if matching.one?
    rescue Error
      nil
    end
    private_class_method :proof

    # "1,000" or "1.000": one separator followed by exactly three digits.
    def self.lone_group?(body)
      body.match?(/\A\d+[.,]\d{3}\z/)
    end
    private_class_method :lone_group?
  end
end
