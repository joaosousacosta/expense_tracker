class SavingsGoal < ApplicationRecord
  belongs_to :user
  has_many :contributions, class_name: "SavingsContribution", dependent: :destroy

  accepts_decimal_comma :target_amount, :starting_amount

  validates :name, presence: true
  validates :target_amount, numericality: { greater_than: 0, less_than: AMOUNT_LIMIT }
  validates :starting_amount, numericality: { greater_than_or_equal_to: 0, less_than: AMOUNT_LIMIT }
  validates_two_decimals :target_amount, :starting_amount
  # Only when it changes, so a goal past its date can still be edited
  validates :target_date, comparison: { greater_than: -> { Date.current }, less_than_or_equal_to: -> { Date.current.next_year(100) } }, allow_nil: true, if: :target_date_changed?
  validate :target_date_exists
  validate :starting_amount_covers_withdrawals, if: -> { starting_amount_changed? && persisted? }

  def saved_amount
    starting_amount + contributions.select(&:persisted?).sum(&:amount)
  end

  private
    # Rails reads a date like 2027-02-30 as nil, which would clear the saved one
    def target_date_exists
      errors.add(:target_date, "is not a valid date") if target_date.nil? && target_date_before_type_cast.present?
    end

    def starting_amount_covers_withdrawals
      errors.add(:starting_amount, "is less than what was already withdrawn") if starting_amount && saved_amount.negative?
    end
end
