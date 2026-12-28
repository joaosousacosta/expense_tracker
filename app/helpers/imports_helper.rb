module ImportsHelper
  IMPORT_FLAGS = {
    duplicate: "Already imported",
    recurring: "Maybe posted by a recurring entry",
    recorded: "Maybe already recorded"
  }.freeze

  HEADER_ROW_CHOICES = 30

  # Taken from the address as it is: Turbo only keeps the scroll and the open hint when a change redirects to that same address
  def preview_position
    { page: params[:page].to_s[/\A\d{1,4}\z/], only: params[:only].presence_in(%w[ problems ]) }.compact
  end

  def import_flag_label(flag) = IMPORT_FLAGS.fetch(flag)

  # The header cells are the statement's text: they are only ever output through ERB (escaped).
  def import_column_options(import)
    import.headers.each_with_index.map { |header, index| [ (header.presence || "Column #{index + 1}").truncate(40), index ] }
  end

  def import_header_row_options(import)
    first = Statement::Table.first_header_row(import.records)
    last = import.records.size - 1
    rows = (first...last).first(HEADER_ROW_CHOICES) | [ import.header_row ]
    rows.map { |index| [ "Row #{index + 1}: #{import.records[index].join(', ').truncate(70)}", index ] }
  end

  # A few values of the amount column(s), to help choose the number format
  def import_amount_samples(import)
    columns = [ import.amount_column, import.debit_column, import.credit_column ].compact
    import.table.rows.flat_map { |cells| cells.values_at(*columns) }.reject(&:blank?).uniq.first(5)
  end

  # The saved format, else the one the values prove, else none: the user is asked
  def import_number_format(import)
    return import.number_format if import.number_format

    Statement::AmountParser.guess_format(import.table.rows.flat_map { |cells| cells.values_at(*[ import.amount_column, import.debit_column, import.credit_column ].compact) }.reject(&:blank?).first(200))&.to_s
  end

  def import_field_class(import, attribute)
    entry_field_class(import, attribute)
  end
end
