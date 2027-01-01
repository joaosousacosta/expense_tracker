require "test_helper"

class HintsTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:one) }

  test "each page that needs one has its own hint next to the title" do
    { root_path => "Dashboard", entries_path => "Entries", recurring_entries_path => "Recurring entries",
      savings_goals_path => "Savings goals", savings_goal_path(savings_goals(:holiday)) => "Savings goal",
      categories_path => "Categories", categorization_rules_path => "Rules", imports_path => "Import",
      insights_path => "Insights", recovery_codes_path => "Recovery codes" }.each do |path, about|
      get path
      assert_hints about
    end
  end

  test "the receipt has a hint, with and without a file" do
    get entry_path(entries(:groceries))
    assert_hints "Receipt"
    attach_receipt entries(:groceries)
    get entry_path(entries(:groceries))
    assert_hints "Receipt"
  end

  test "an import explains the columns and, once there is one, the preview" do
    import = Import.from_upload(users(:one), uploaded("Date,Description,Amount\n2026-03-02,Coffee,-3.50\n"))
    get import_path(import)
    assert_hints "Check the columns"

    patch import_path(import), params: { import: { header_row: 0, date_column: 0, description_column: 1, amount_column: 2, number_format: "us" } }
    get import_path(import)
    assert_hints "Check the columns", "Preview"
  end

  test "forms and the pages for signing in have none" do
    [ new_entry_path, edit_entry_path(entries(:groceries)), new_category_path, new_recurring_entry_path, new_savings_goal_path,
      new_categorization_rule_path, new_import_path, new_two_factor_replacement_path ].each do |path|
      get path
      assert_hints
    end

    sign_out
    [ new_session_path, new_registration_path, new_password_path ].each do |path|
      get path
      assert_hints
    end
  end

  private
    def assert_hints(*topics)
      assert_response :success
      assert_equal topics.map { |topic| "Help: #{topic}" }, css_select("[data-hint-target=details] > summary").map { |button| button["aria-label"] }
      assert_select "h1 details, h2 details", 0

      topics.each do |topic|
        # The styles that show the text look for both in the same group
        assert_select "[data-controller=hint]", count: topics.size
        assert_select "[data-controller=hint]:has(summary[aria-label='Help: #{topic}'])" do |(group)|
          id = group.at_css("summary")["aria-controls"]
          assert_equal 1, css_select("##{id}").size
          assert_operator group.css("##{id} li").size, :>=, 3
        end
      end
    end
end
