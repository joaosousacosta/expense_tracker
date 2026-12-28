require "application_system_test_case"

class CategoriesTest < ApplicationSystemTestCase
  test "a budget and an entry typed with a decimal comma" do
    sign_in_through_form(users(:one))

    click_on "Categories"
    click_on "New category"
    fill_in "Name", with: "Books"
    select "expense", from: "Kind"
    fill_in "Budget limit", with: "12,50"
    click_on "Create Category"
    assert_text "Category was successfully created."
    assert_equal 12.5, Category.find_by!(name: "Books").budget_limit

    click_on "Entries"
    click_on "New entry"
    fill_in "Amount", with: "7,95"
    fill_in "Date", with: Date.current
    fill_in "Description", with: "Paperback"
    select "Books", from: "Category"
    click_on "Create Entry"
    assert_text "Entry was successfully created."
    assert_equal 7.95.to_d, Entry.find_by!(description: "Paperback").amount
  end

  test "choosing a colour with the keyboard, with warnings as it changes" do
    sign_in_through_form(users(:one))
    click_on "Categories"
    click_on "New category"
    fill_in "Name", with: "Books"
    assert_checked_field "Lavender", visible: :all
    assert_no_text "Already used by"

    find_field("Lavender", visible: :all).send_keys(:arrow_left)
    assert_checked_field "Ochre", visible: :all
    assert_selector "fieldset svg", count: 1
    assert_selector "label", text: "Ochre" do |label|
      label.has_css?("svg")
    end
    assert_text "Already used by Salary. You can still choose it."

    find_field("Ochre", visible: :all).send_keys(:arrow_right, :arrow_right)
    assert_checked_field "Plum", visible: :all
    assert_no_text "Already used by"
    find_field("Plum", visible: :all).send_keys(:enter)

    assert_text "Category was successfully created."
    assert_equal "#900078", Category.find_by!(name: "Books").color
  end

  test "a colour of one's own is selected by picking it, and warns when it is hard to see" do
    sign_in_through_form(users(:one))
    visit edit_category_url(categories(:food))
    assert_checked_field "Blue", visible: :all

    pick_color "#fffff0"
    assert_checked_field "Other colour", visible: :all
    assert_text "Hard to see on this background."

    pick_color "#9c780c"
    assert_text "Already used by Salary."
    assert_no_text "Hard to see on this background."

    click_on "Update Category"
    assert_text "Category was successfully updated."
    assert_selector "#color_warnings", text: "Already used by Salary."
    assert_equal "#9C780C", categories(:food).reload.color
  end

  test "going back to a category doesn't say again that it was updated" do
    sign_in_through_form(users(:one))
    visit edit_category_url(categories(:food))
    mark_page
    fill_in "Name", with: "Meals"
    click_on "Update Category"
    assert_text "Category was successfully updated."
    click_on "Back to categories"
    assert_selector "h1", text: "Categories"
    assert_no_selector "html[data-turbo-preview]"

    go_back
    assert_selector "h1", text: "Showing category"
    assert_text "Meals"
    assert_no_text "Category was successfully updated."
    assert page_not_reloaded?
  end

  test "the name of every colour fits its option, also when selected" do
    sign_in_through_form(users(:one))
    visit new_category_url
    assert_selector "fieldset label:has(input[type=radio])", count: Category::Color::SUGGESTED.size + 1

    [ 360, 640, 768, 1023, 1024 ].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 900, deviceScaleFactor: 1, mobile: false)
      assert_equal width, evaluate_script("window.innerWidth")
      assert_empty colors_that_do_not_fit, "cut off at #{width}px"
    end
  ensure
    # The browser is shared with the tests that run after this one
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  private
    # Selects each colour in turn, because the selected name is in bold and takes more room
    def colors_that_do_not_fit
      evaluate_script(<<~JS)
        [...document.querySelectorAll("fieldset label:has(input[type=radio])")].filter(label => {
          label.querySelector("input").checked = true
          const name = document.createRange()
          name.selectNodeContents(label)
          const style = getComputedStyle(label)
          return name.getBoundingClientRect().right > label.getBoundingClientRect().right - parseFloat(style.paddingRight) + 0.5
        }).map(label => label.textContent.trim())
      JS
    end

    # The browser's own colour dialog can't be driven, so this does what it does when a colour is chosen
    def pick_color(color)
      execute_script(<<~JS, find_field("category[custom_color]"), color)
        arguments[0].value = arguments[1]
        arguments[0].dispatchEvent(new Event("input", { bubbles: true }))
        arguments[0].dispatchEvent(new Event("change", { bubbles: true }))
      JS
    end
end
