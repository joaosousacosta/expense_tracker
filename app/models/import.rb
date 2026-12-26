# A statement a user uploaded, kept as encrypted rows until it is confirmed or purged (24 hours at most).
# What survives the purge is the column mapping, so the next file with the same headers starts mapped.
class Import < ApplicationRecord
  MAX_BYTES = 1.megabyte
  MAX_LINES = 2000
  MAX_COLUMNS = 30
  MAX_PENDING = 3
  MAX_SKELETONS = 20
  LIFETIME = 24.hours
  NUMBER_FORMATS = %w[eu us].freeze
  COLUMN_FIELDS = %i[date_column description_column amount_column debit_column credit_column].freeze
  MAPPING_FIELDS = (COLUMN_FIELDS + %i[number_format]).freeze

  belongs_to :user
  has_many :rows, -> { order(:position) }, class_name: "ImportRow", dependent: :delete_all

  serialize :headers, coder: JSON
  encrypts :headers

  before_validation { self.number_format = number_format.presence }
  validate :mapping_is_valid, on: :mapping

  scope :live, -> { where(purged_at: nil, created_at: LIFETIME.ago..) }

  class << self
    # Reads an uploaded file into a new import. Every check raises Statement::Error with a fixed message:
    # nothing from the file may reach a log or an error page. The line limit comes before the CSV parser,
    # which runs once per delimiter and would be slow on a hostile file.
    def from_upload(user, file)
      data = read(file)
      check_lines(data)
      table = Statement::Table.parse(Statement::Decoder.call(data))
      raise Statement::Error, "The file has more than #{MAX_COLUMNS} columns." if table.records.any? { |cells| cells.size > MAX_COLUMNS }
      raise Statement::Error, "The statement has no rows below the header." if table.rows.empty?

      transaction do
        # Two uploads at once can't both pass the cap: SQLite has no row locks, but Rails starts write
        # transactions with BEGIN IMMEDIATE, which serialises them (with_lock covers other databases)
        user.with_lock do
          raise Statement::Error, "You already have #{MAX_PENDING} imports waiting. Discard or finish an earlier import first." if user.imports.live.count >= MAX_PENDING

          user.imports.build(delimiter: table.delimiter).tap do |import|
            import.use_header(table)
            import.save!
            # insert_all still encrypts (it goes through the attribute type) and is ten times faster than create!
            ImportRow.insert_all(table.records.each_with_index.map { |cells, position| { import_id: import.id, position: position, cells: cells } })
          end
        end
      end
    end

    # Keyed with the app's secret, so the stored value says nothing about the header text.
    def signature_for(headers)
      key = Rails.application.key_generator.generate_key("import_signature", 32)
      OpenSSL::HMAC.hexdigest("SHA256", key, headers.map { |header| CategorizationRule.normalize(header) }.join("\0"))
    end

    # Runs for every user (like PostRecurringEntriesJob), so it doesn't go through Current.user.
    def purge_stale
      where(purged_at: nil, created_at: ...LIFETIME.ago).find_each(&:purge!)
      prune_skeletons
    end

    private
      def read(file)
        raise Statement::Error, "Choose a CSV file." unless file.is_a?(ActionDispatch::Http::UploadedFile)
        raise Statement::Error, "The file is larger than 1 MB." if file.size > MAX_BYTES

        file.read(MAX_BYTES + 1).to_s.b
      end

      def check_lines(data)
        # "\n", "\r\n" and a lone "\r" each end one line, so mixed endings can't slip under the limit
        lines = data.count("\n") + data.scan(/\r(?!\n)/).size
        lines += 1 unless data.empty? || data.end_with?("\n", "\r")
        raise Statement::Error, "The file has more than #{MAX_LINES} lines." if lines > MAX_LINES
      end

      def prune_skeletons
        skeletons = where.not(purged_at: nil)
        skeletons.group(:user_id).having("COUNT(*) > ?", MAX_SKELETONS).pluck(:user_id).each do |user_id|
          keep = skeletons.where(user_id: user_id).order(created_at: :desc, id: :desc).limit(MAX_SKELETONS).pluck(:id)
          skeletons.where(user_id: user_id).where.not(id: keep).delete_all
        end
      end
  end

  def mapped? = mapped_at.present?

  # The same test as the `live` scope, for a record that has just been reloaded
  def live? = purged_at.nil? && created_at >= LIFETIME.ago

  # Derived afresh on every call from the stored rows and the owner's current rules and categories
  def preview
    Preview.new(self, rules: user.categorization_rules.ordered.includes(:category).to_a, categories: user.categories.to_a)
  end

  # An import always has rows, unless it was confirmed, discarded or purged after it was loaded
  def records = @records ||= rows.map(&:cells).presence || raise(ActiveRecord::RecordNotFound)

  # The rows below the header: the preamble and the header line are never entries
  def data_rows = rows.where(position: (header_row + 1)..)

  def table = @table ||= Statement::Table.from_records(records, delimiter: delimiter, header_row: header_row)

  # Changes whenever the columns are read differently, so a form opened before that can be told apart
  def mapping_version = [ header_row, *MAPPING_FIELDS.map { |field| self[field] } ].join("-")

  # The lock every write to an import or its rows takes, so none of them can interleave with a confirmation
  def with_live_lock
    with_lock do
      raise ActiveRecord::RecordNotFound unless live?

      yield
    end
  end

  # Choices made on rows belong to the mapping they were made under, so another mapping clears them
  def update_mapping(attributes)
    with_live_lock do
      assign_attributes(attributes)
      remapped = MAPPING_FIELDS.any? { |field| attribute_changed?(field) }
      self.mapped_at = Time.current
      saved = save(context: :mapping)
      self.mapped_at = mapped_at_was unless saved
      clear_row_choices if saved && remapped
      saved
    end
  end

  # The stored rows are re-read with another header row; the mapping starts over from the guess.
  def change_header_row(row)
    new_table = Statement::Table.from_records(records, delimiter: delimiter, header_row: row) if row.is_a?(Integer)
    return errors.add(:header_row, "is not a valid header row for this file") && false if new_table.nil? || new_table.rows.empty?

    with_live_lock do
      use_header(new_table)
      self.mapped_at = nil
      save!
      clear_row_choices
    end
    @table = new_table
    true
  rescue Statement::Error
    errors.add(:header_row, "is not a valid header row for this file")
    false
  end

  # Rows go first, the skeleton (mapping only) stays when the user had confirmed a mapping.
  def purge!
    return destroy! unless mapped?

    transaction do
      rows.delete_all
      update!(headers: nil, purged_at: Time.current)
    end
  end

  def use_header(table)
    self.header_row = table.header_row
    self.headers = table.headers
    self.row_count = table.rows.size
    self.signature = self.class.signature_for(table.headers)
    suggest_mapping
  end

  private
    def clear_row_choices
      rows.update_all(category_id: nil, skipped: false, correction: nil, included_flag: nil)
    end

    # The last confirmed mapping for the same headers, else a guess from the header words.
    def suggest_mapping
      previous = user.imports.where(signature: signature).where.not(mapped_at: nil).where.not(id: id).order(mapped_at: :desc, id: :desc).first
      attrs = if previous
        previous.attributes.slice(*MAPPING_FIELDS.map(&:to_s))
      else
        guess = Statement::ColumnGuess.call(headers)
        { "date_column" => guess[:date], "description_column" => guess[:description], "amount_column" => guess[:amount],
          "debit_column" => guess[:debit], "credit_column" => guess[:credit], "number_format" => nil }
      end
      assign_attributes(attrs)
    end

    def mapping_is_valid
      errors.add(:number_format, "must be chosen") unless NUMBER_FORMATS.include?(number_format)

      indexes = COLUMN_FIELDS.index_with { |field| column_index(field) }
      indexes.each do |field, index|
        errors.add(field, "must be a column of the file") if index == :invalid || (index.nil? && %i[date_column description_column].include?(field))
      end
      used = indexes.values.grep(Integer)
      errors.add(:base, "Each column can only be used once.") if used.uniq.size != used.size

      split = indexes[:debit_column] && indexes[:credit_column]
      single = indexes[:amount_column]
      valid = single ? !indexes[:debit_column] && !indexes[:credit_column] : split
      errors.add(:base, "Use one amount column, or a debit and a credit column.") unless valid
    end

    # Integer, nil when left blank, :invalid for anything else (the typed value is checked, not its cast)
    def column_index(field)
      raw = public_send(:"#{field}_before_type_cast")
      return if raw.blank?

      index = Integer(raw.to_s, 10, exception: false)
      index&.between?(0, headers.size - 1) ? index : :invalid
    end
end
