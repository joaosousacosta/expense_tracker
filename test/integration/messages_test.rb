require "test_helper"

class MessagesTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "a message about what was just done stays out of the pages Turbo keeps for Back" do
    category = categories(:food)
    goal = savings_goals(:holiday)
    entry = { amount: 5, date: Date.current, description: "Coffee", category_id: category.id }

    { "Entry page" => -> { post entries_url, params: { entry: entry } },
      "Entries" => -> { delete entry_url(Entry.last) },
      "Category" => -> { patch category_url(category), params: { category: { name: "Meals" } } },
      "Savings goal" => -> { patch savings_goal_url(goal), params: { savings_goal: { name: "Trip" } } },
      "Rules" => -> { delete categorization_rule_url(users(:one).categorization_rules.first) },
      "Recurring entries" => -> { delete recurring_entry_url(users(:one).recurring_entries.first) },
      "Savings goals" => -> { delete savings_goal_url(goal) },
      "Categories" => -> { delete category_url(category) } }.each do |page, action|
      action.call
      follow_redirect!
      assert_select "#notice[data-turbo-temporary]", 1, page
    end
  end

  test "so does a message about what couldn't be done" do
    goal = savings_goals(:holiday)
    goal.contributions.create!(withdrawal: true, amount: 120, date: Date.current)
    delete savings_goal_contribution_url(goal, savings_contributions(:holiday_first))
    follow_redirect!
    assert_select "#alert[role=alert][data-turbo-temporary]", 1

    get entry_receipt_url(entries(:groceries))
    follow_redirect!
    assert_select "#alert[role=alert][data-turbo-temporary]", 1
  end

  # Screen readers announce what changes inside a region that was already on the page
  test "the dashboard and the import have an empty region waiting for a message" do
    import = Import.from_upload(users(:one), uploaded("Date,Description,Amount\n2026-03-02,Coffee,-3.50\n"))

    [ root_url, import_url(import) ].each do |url|
      get url
      assert_select "#flash[role=status]", { count: 1, text: "" }, url
    end
  end

  test "an error is announced by itself, not from inside the region for the other messages" do
    import = Import.from_upload(users(:one), uploaded("Date,Description,Amount\n2026-03-02,Coffee,-3.50\n"))
    post import_confirmation_url(import)
    follow_redirect!

    assert_select "#alert[role=alert]", 1
    assert_select "[role=status] [role=alert]", 0
  end
end
