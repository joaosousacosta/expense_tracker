require "application_system_test_case"

class ReceiptsTest < ApplicationSystemTestCase
  test "attaching, viewing, replacing and removing a receipt" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    within("turbo-frame#entry_#{entries(:groceries).id}") { click_on "Show" }

    attach_file "File", file_fixture("receipts/receipt.png")
    click_on "Attach receipt"
    assert_text "Receipt attached."

    thumbnail = find("img[alt='Receipt thumbnail']")
    assert_operator thumbnail.evaluate_script("this.decode().then(() => this.naturalWidth)"), :>, 0

    receipt_window = window_opened_by { click_on "View receipt" }
    within_window(receipt_window) do
      assert_selector "img"
      assert_operator evaluate_script("document.images[0].naturalWidth"), :>, 0
      receipt_window.close
    end

    attach_file "File", file_fixture("receipts/receipt.pdf")
    click_on "Replace receipt"
    assert_text "PDF,"
    assert_no_selector "img[alt='Receipt thumbnail']"

    click_on "Remove receipt"
    within("dialog[open]") do
      assert_text "Delete this receipt?"
      click_on "Delete"
    end
    assert_text "Receipt removed."
    assert_no_link "View receipt"
    assert_button "Attach receipt"
  end

  test "a new receipt shows its own thumbnail without a reload" do
    attach_receipt(entries(:groceries))
    sign_in_through_form(users(:one))
    visit entry_url(entries(:groceries))
    assert_equal [ 180, 240 ], thumbnail_size

    Tempfile.create([ "wide", ".jpg" ]) do |wide|
      Vips::Image.black(480, 120).write_to_file(wide.path)
      attach_file "File", wide.path
      click_on "Replace receipt"
      assert_text "Receipt attached."
      assert_equal [ 240, 60 ], thumbnail_size
    end

    click_on "Remove receipt"
    within("dialog[open]") { click_on "Delete" }
    assert_text "Receipt removed."
    attach_file "File", file_fixture("receipts/receipt.png")
    click_on "Attach receipt"
    assert_text "Receipt attached."
    assert_equal [ 180, 240 ], thumbnail_size
  end

  test "a file of the wrong type is explained on the entry page" do
    sign_in_through_form(users(:one))
    click_on "Entries"
    within("turbo-frame#entry_#{entries(:groceries).id}") { click_on "Show" }

    attach_file "File", file_fixture("statements/tab_us_numbers.csv")
    click_on "Attach receipt"

    assert_text "Choose a JPEG, PNG, WebP or PDF file."
  end

  test "a receipt whose file is gone is explained on the entry page and can be replaced" do
    receipt = attach_receipt(entries(:groceries))
    ActiveStorage::Blob.service.delete(receipt.key)
    sign_in_through_form(users(:one))
    visit entry_url(entries(:groceries))

    receipt_window = window_opened_by { click_on "View receipt" }
    within_window(receipt_window) do
      assert_selector "#alert", text: "The receipt's file is missing."
      receipt_window.close
    end

    click_on "Download"
    assert_selector "#alert", text: "The receipt's file is missing."
    assert_selector "h1", text: "Showing entry"

    attach_file "File", file_fixture("receipts/receipt.png")
    click_on "Replace receipt"
    assert_text "Receipt attached."
    assert_no_selector "#alert"
  end

  private
    def thumbnail_size
      find("img[alt='Receipt thumbnail']").evaluate_script("this.decode().then(() => [ this.naturalWidth, this.naturalHeight ])")
    end
end
