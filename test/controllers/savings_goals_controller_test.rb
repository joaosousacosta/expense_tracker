require "test_helper"

class SavingsGoalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @goal = savings_goals(:holiday)
    sign_in_as users(:one)
  end

  test "index only lists the current user's goals" do
    get savings_goals_url
    assert_response :success
    assert_match "Holiday", response.body
    refute_match "Car", response.body
  end

  test "should get new, edit and show" do
    [ new_savings_goal_url, edit_savings_goal_url(@goal), savings_goal_url(@goal) ].each do |url|
      get url
      assert_response :success
    end
  end

  test "creates a goal for the current user, whatever user_id is sent" do
    assert_difference("users(:one).savings_goals.count") do
      post savings_goals_url, params: { savings_goal: { name: "Laptop", target_amount: 1200, starting_amount: 0, user_id: users(:two).id } }
    end
    assert_redirected_to savings_goal_url(SavingsGoal.last)
  end

  test "invalid data shows the form again" do
    assert_no_difference("SavingsGoal.count") do
      post savings_goals_url, params: { savings_goal: { name: "", target_amount: 1200, starting_amount: "" } }
    end
    assert_response :unprocessable_content
    assert_select "#error_explanation"

    patch savings_goal_url(@goal), params: { savings_goal: { target_amount: 0 } }
    assert_response :unprocessable_content
  end

  test "amounts with more than two decimals are refused instead of rounded" do
    assert_no_difference("SavingsGoal.count") do
      post savings_goals_url, params: { savings_goal: { name: "Laptop", target_amount: "1200.005", starting_amount: "0.001" } }
    end
    assert_response :unprocessable_content
    assert_match "Target amount must have at most two decimals", response.body
    assert_match "Starting amount must have at most two decimals", response.body
  end

  test "a target date more than a hundred years away is refused" do
    patch savings_goal_url(@goal), params: { savings_goal: { target_date: "20266-01-01" } }
    assert_response :unprocessable_content
    assert_match "Target date must be less than or equal to", response.body
  end

  test "a target date that doesn't exist is refused and the saved one stays" do
    @goal.update!(target_date: 1.year.from_now.to_date)

    assert_no_changes -> { @goal.reload.attributes } do
      patch savings_goal_url(@goal), params: { savings_goal: { name: "Long holiday", target_date: "2027-02-30" } }
    end
    assert_response :unprocessable_content
    assert_match "Target date is not a valid date", response.body
  end

  test "updates and deletes a goal" do
    patch savings_goal_url(@goal), params: { savings_goal: { name: "Long holiday" } }
    assert_redirected_to savings_goal_url(@goal)
    assert_equal "Long holiday", @goal.reload.name

    assert_difference("SavingsGoal.count", -1) { delete savings_goal_url(@goal) }
    assert_redirected_to savings_goals_url
  end

  test "another user's goal is not found" do
    other = savings_goals(:car)

    [ savings_goal_url(other), edit_savings_goal_url(other) ].each do |url|
      get url
      assert_response :not_found
    end

    patch savings_goal_url(other), params: { savings_goal: { name: "Hijacked" } }
    assert_response :not_found
    assert_equal "Car", other.reload.name

    assert_no_difference("SavingsGoal.count") { delete savings_goal_url(other) }
    assert_response :not_found
  end

  test "redirects to sign in when not authenticated" do
    sign_out
    get savings_goals_url
    assert_redirected_to new_session_url
  end
end
