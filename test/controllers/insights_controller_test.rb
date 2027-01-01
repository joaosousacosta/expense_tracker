require "test_helper"

class InsightsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @food = categories(:food)
    travel_to Time.utc(2026, 12, 22, 12)
    Entry.delete_all
    sign_in_as @user
  end

  test "redirects to sign in when not authenticated" do
    sign_out
    get insights_url
    assert_redirected_to new_session_url
  end

  test "compares the month so far with the same days of the months before" do
    history
    spend "2026-12-05", 150

    get insights_url
    assert_response :success
    assert_select "#comparison", text: /150\.00 €.*1 to 22 December 2026.*same days of October 2026 and November 2026.*100\.00 €.*50\.00 € more \(50%\)/m
    assert_select "#increases li", text: /Food.*150\.00 €.*100\.00 €.*50%/m
  end

  test "says less when less was spent" do
    history
    spend "2026-12-05", 75

    get insights_url
    assert_select "#comparison", text: /25\.00 € less \(25%\)/
    assert_select "#increases", text: /No category rose/
  end

  test "a difference under half a percent isn't shown as 0%" do
    history
    spend "2026-12-05", 100.30

    get insights_url
    assert_select "#comparison", text: /0\.30 € more \(less than 1%\)/
  end

  test "a past month is shown whole" do
    spend "2026-09-01", 100
    history
    get insights_url(month: "2026-11")

    assert_select "#comparison", text: /in November 2026/
    assert_select "#comparison", text: /same days/, count: 0
    assert_select "[data-controller=month-picker] summary", text: "November 2026"
  end

  test "says what is missing when there is not enough history" do
    spend "2026-12-05", 150
    get insights_url

    assert_select "#comparison", text: /150\.00 €.*at least 2 of the 3 months before/m
    assert_select "#increases", text: /at least 2 of the 3 months before/
  end

  test "shows the recurring share" do
    spend "2026-12-05", 100
    @food.entries.create!(date: "2026-12-01", recurring_on: "2026-12-01", amount: 300, description: "Rent")
    get insights_url

    assert_select "#recurring", text: /300\.00 €.*75%/m
  end

  test "an empty month divides by nothing" do
    get insights_url
    assert_response :success
    assert_select "#recurring", text: /No expenses recorded/
  end

  test "a month that hasn't started has a message and no insights" do
    get insights_url(month: "2027-01")
    assert_response :success
    assert_select "p", text: /January 2027 hasn't started yet/
    assert_select "#comparison, #forecast, #unusual", count: 0
  end

  test "forecasts the end of the current month only" do
    history
    spend "2026-11-28", 50
    spend "2026-12-05", 150

    get insights_url
    assert_select "#forecast", text: /like October 2026 and November 2026.*about 175\.00 €.*150\.00 € so far.*25\.00 €.*after day 22/m

    spend "2026-12-24", 80
    get insights_url
    assert_select "#forecast", text: /at least 230\.00 €.*80\.00 € already recorded/m

    get insights_url(month: "2026-11")
    assert_select "#forecast", count: 0
  end

  test "lists unusual expenses with a link to the entry" do
    5.times { |n| spend "2026-11-0#{n + 1}", 10 }
    unusual = spend "2026-12-05", 45
    spend "2026-12-24", 500
    get insights_url

    assert_select "#unusual li", count: 1
    assert_select "#unusual li", text: /4\.5 times the median in Food \(10\.00 €\).*45\.00 €/m
    assert_select "#unusual a[href=?]", entry_path(unusual), text: "Something"
  end

  test "tells apart nothing unusual from too little history" do
    get insights_url
    assert_select "#unusual", text: /at least 5 expenses/

    5.times { |n| spend "2026-11-0#{n + 1}", 10 }
    get insights_url
    assert_select "#unusual", text: /No expense stands out/
  end

  test "malformed months fall back to the current one" do
    spend "2026-12-05", 150
    [ { month: "nonsense" }, { month: "99999-01" }, { month: [ "2026-11" ] }, { month: { a: "b" } }, { month: "0000-00" } ].each do |params|
      get insights_url(params)
      assert_response :success
      assert_select "[data-controller=month-picker] summary", text: "December 2026"
    end
  end

  test "the earliest year possible doesn't fail" do
    get insights_url(month: "0000-01")
    assert_response :success
  end

  test "only counts the current user's entries" do
    history
    %w[2026-10-05 2026-11-05 2026-12-05].each { |date| spend date, 7777, categories(:rent) }
    get insights_url

    assert_no_match "Rent", response.body
    assert_no_match "7,777", response.body
  end

  test "escapes descriptions" do
    5.times { |n| spend "2026-11-0#{n + 1}", 10 }
    spend("2026-12-05", 500).update!(description: "<img src=x onerror=alert(1)>")
    get insights_url

    assert_select "#unusual img", count: 0
    assert_select "#unusual a", text: /<img src=x/
  end

  test "escapes category names" do
    history
    5.times { spend "2026-11-05", 1 }
    @food.update!(name: "<img src=x onerror=alert(1)>")
    spend "2026-12-05", 500
    get insights_url

    assert_select "#increases img, #unusual img", count: 0
    assert_select "#increases li", text: /<img src=x/
  end

  test "the number of queries doesn't grow with the categories" do
    history
    counts = [ 2, 30 ].map do |categories|
      categories.times do |n|
        category = @user.categories.create!(name: "Extra #{n}", kind: "expense")
        %w[2026-10-05 2026-11-05].each { |date| 3.times { spend date, 3, category } }
        spend "2026-12-05", 100 + n, category
      end
      queries = 0
      ActiveSupport::Notifications.subscribed(->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }, "sql.active_record") { get insights_url }
      queries
    end

    assert_equal counts.first, counts.last
  end

  private
    def spend(date, amount, category = @food)
      category.entries.create!(date: date, amount: amount, description: "Something")
    end

    def history
      spend "2026-10-01", 100
      spend "2026-11-05", 100
    end
end
