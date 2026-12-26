require "test_helper"

class SavingsGoalTest < ActiveSupport::TestCase
  setup { @goal = savings_goals(:holiday) }

  test "saved amount adds the starting amount and every contribution" do
    @goal.contributions.create!(withdrawal: true, amount: 20, date: Date.current)
    assert_equal 130, @goal.reload.saved_amount
  end

  test "requires a name and a positive target that fits its column" do
    goal = SavingsGoal.new(user: users(:one), target_amount: "1e400")
    assert_not goal.valid?
    assert_equal %i[name target_amount], goal.errors.attribute_names.sort
  end

  test "a new target date must be in the future, but a goal past its date can still be edited" do
    @goal.target_date = Date.current
    assert_not @goal.valid?

    @goal.update!(target_date: Date.current + 1)
    travel 1.week
    assert @goal.reload.update(name: "Beach holiday")
  end

  test "a target date that doesn't exist is refused, with or without one saved" do
    [ nil, Date.current + 1 ].each do |saved|
      @goal.update!(target_date: saved)

      [ "2027-02-30", "2027-13-01", "soon" ].each do |typed|
        assert_not @goal.update(target_date: typed), "#{typed} over #{saved.inspect}"
        assert_equal [ "is not a valid date" ], @goal.errors[:target_date]
        @goal.reload
        saved ? assert_equal(saved, @goal.target_date) : assert_nil(@goal.target_date)
      end
    end
    assert_not SavingsGoal.new(user: users(:one), name: "Laptop", target_amount: 1200, target_date: "2027-02-30").valid?
  end

  test "a blank target date clears the saved one" do
    [ "", "  ", nil ].each do |blank|
      @goal.update!(target_date: Date.current + 1)
      @goal.update!(target_date: blank)
      assert_nil @goal.reload.target_date, blank.inspect
    end
  end

  test "the starting amount can't be lowered below what was withdrawn" do
    @goal.contributions.create!(withdrawal: true, amount: 120, date: Date.current)

    assert_not @goal.reload.update(starting_amount: 50)
    assert @goal.errors.include?(:starting_amount)
    assert @goal.update(starting_amount: 70)
  end

  test "a withdrawal can empty the goal but not overdraw it" do
    assert_not @goal.contributions.new(withdrawal: true, amount: 150.01, date: Date.current).valid?
    assert @goal.contributions.new(withdrawal: true, amount: 150, date: Date.current).valid?
  end

  test "a contribution needs a positive amount that fits its column and a date that isn't in the future" do
    [ "", "0", "0.001", "-5", "1,000", "1e400" ].each do |amount|
      assert_not SavingsContribution.new(savings_goal: @goal, amount: amount, date: Date.current).valid?, "#{amount.inspect} should be rejected"
    end
    assert_not SavingsContribution.new(savings_goal: @goal, amount: 5, date: Date.tomorrow).valid?
    assert_not SavingsContribution.new(savings_goal: @goal, amount: 5, date: nil).valid?
  end

  test "money already withdrawn can't be deleted" do
    @goal.contributions.create!(withdrawal: true, amount: 120, date: Date.current)

    assert_not savings_contributions(:holiday_first).destroy
    assert SavingsContribution.exists?(savings_contributions(:holiday_first).id)
  end

  test "deleting a goal or a user deletes the contributions, withdrawals included" do
    @goal.contributions.create!(withdrawal: true, amount: 120, date: Date.current)

    assert_difference("SavingsContribution.count", -2) { @goal.reload.destroy! }
    assert_difference("SavingsContribution.count", -1) { users(:two).destroy! }
  end
end
