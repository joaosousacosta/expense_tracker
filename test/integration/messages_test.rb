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

  test "every list of errors is an alert, outside the region for the other messages" do
    import = Import.from_upload(users(:one), uploaded("Date,Description,Amount\n2026-03-02,Coffee,-3.50\n"))
    assert import.update_mapping(number_format: "us", date_column: 0, description_column: 1, amount_column: 2)
    row = import.rows.find_by!(position: 1)
    get root_url
    assert_select "#quick_entry_form", 1
    assert_select "[role=status] #quick_entry_form", 0

    turbo_stream = { "Accept" => "text/vnd.turbo-stream.html, text/html" }

    { "Entry" => -> { post entries_url, params: { entry: { amount: "" } } },
      "Quick entry" => -> { post quick_entry_url, params: { entry: { amount: "" } }, headers: turbo_stream },
      "Category" => -> { post categories_url, params: { category: { name: "" } } },
      "Rule" => -> { post categorization_rules_url, params: { categorization_rule: { pattern: "" } } },
      "Recurring entry" => -> { post recurring_entries_url, params: { recurring_entry: { amount: "" } } },
      "Savings goal" => -> { post savings_goals_url, params: { savings_goal: { name: "" } } },
      "Deposit" => -> { post savings_goal_contributions_url(savings_goals(:holiday)), params: { savings_contribution: { amount: "" } } },
      "Import columns" => -> { patch import_url(import), params: { import: { date_column: "" } } },
      "Import row" => -> { patch import_row_url(import, row), params: { mapping: import.mapping_version, correction: { amount: "0" } } },
      "Sign up" => -> { sign_out; post registration_url, params: { user: { email_address: "" } } } }.each do |form, action|
      action.call
      assert_response :unprocessable_content, form
      assert_select "#error_explanation[role=alert]", 1, form
      assert_select "[role=status] #error_explanation", 0, form
    end
  end
end
