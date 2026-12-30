require "test_helper"

class ReceiptsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @entry = entries(:groceries)
    @other = entries(:landlord)
    sign_in_as users(:one)
  end

  test "attaches a receipt" do
    upload @entry

    assert_redirected_to entry_url(@entry)
    assert_equal "Receipt attached.", flash[:notice]
    assert @entry.reload.receipt.attached?
  end

  test "says why a file was not accepted" do
    post entry_receipt_url(@entry), params: { file: Rack::Test::UploadedFile.new(StringIO.new("<html>"), "image/png", original_filename: "photo.png") }
    follow_redirect!

    assert_select "#alert", "Choose a JPEG, PNG, WebP or PDF file."
    assert_not @entry.reload.receipt.attached?
  end

  test "a missing file or a signed id is not accepted" do
    signed_id = attach_receipt(@other).blob.signed_id

    [ {}, { file: signed_id }, { file: { signed_id: signed_id } } ].each do |params|
      post entry_receipt_url(@entry), params: params
      assert_redirected_to entry_url(@entry)
      assert_equal "Choose a JPEG, PNG, WebP or PDF file.", flash[:alert]
    end
    assert_not @entry.reload.receipt.attached?
  end

  test "the entry forms can't attach a receipt" do
    signed_id = attach_receipt(@other).blob.signed_id

    patch entry_url(@entry), params: { entry: { description: "Changed", receipt: signed_id } }

    assert_equal "Changed", @entry.reload.description
    assert_not @entry.receipt.attached?
  end

  test "shows the receipt inline under a neutral name" do
    receipt = attach_receipt(@entry)

    get entry_receipt_url(@entry)

    assert_response :success
    assert_equal "image/png", response.media_type
    assert_equal receipt.download, response.body.b
    assert_match(/\Ainline; filename="receipt-#{@entry.date.iso8601}\.png"/, response.headers["Content-Disposition"])
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
    assert_match "no-store", response.headers["Cache-Control"]
    assert_no_match "public", response.headers["Cache-Control"]
  end

  test "downloads the receipt" do
    attach_receipt(@entry, "receipt.pdf")

    get entry_receipt_url(@entry, download: 1)

    assert_equal "application/pdf", response.media_type
    assert_match(/\Aattachment; filename="receipt-#{@entry.date.iso8601}\.pdf"/, response.headers["Content-Disposition"])
  end

  # Also where a sign-in lands when the session expired during an upload
  test "an entry without a receipt goes back to its page" do
    get entry_receipt_url(@entry)

    assert_redirected_to entry_url(@entry)
    assert_equal "This entry has no receipt.", flash[:alert]
  end

  test "a file missing from storage goes back to the entry and says what to do" do
    receipt = attach_receipt(@entry)
    ActiveStorage::Blob.service.delete(receipt.key)

    [ entry_receipt_url(@entry), entry_receipt_url(@entry, download: 1) ].each do |url|
      get url
      assert_redirected_to entry_url(@entry)
      assert_nil response.headers["Content-Disposition"]
      follow_redirect!
      assert_select "#alert", "The receipt's file is missing. Attach it again or remove the receipt."
      assert_select "button", "Remove receipt"
      assert_select "input[type=submit][value=?]", "Replace receipt"
    end
  end

  test "a damaged file is not shown, but what is left can be downloaded" do
    %w[receipt.png receipt.pdf].each do |name|
      receipt = attach_receipt(@entry, name)
      half = receipt.download.first(receipt.byte_size / 2)
      altered = receipt.download.tap { |content| content.setbyte(-1, content.getbyte(-1) ^ 1) }

      { "cut" => half, "altered" => altered }.each do |how, content|
        damage receipt, content

        get entry_receipt_url(@entry)
        assert_redirected_to entry_url(@entry), "#{name} #{how}"
        assert_nil response.headers["Content-Disposition"]
        assert_match "no-store", response.headers["Cache-Control"]
        follow_redirect!
        assert_select "#alert", "The receipt's file is damaged. Download it to keep what is left, then attach it again or remove the receipt."
        assert_select "a[href=?]", entry_receipt_path(@entry, download: 1), "Download"

        get entry_receipt_url(@entry, download: 1)
        assert_response :success
        assert_equal content, response.body.b, "#{name} #{how}"
        assert_match(/\Aattachment;/, response.headers["Content-Disposition"])
      end
    end
  end

  test "there is no thumbnail to make from a damaged file" do
    damage attach_receipt(@entry), "damaged"

    get thumbnail_entry_receipt_url(@entry)

    assert_response :not_found
    assert_empty response.body
    assert_empty flash
  end

  test "another user's damaged receipt is as unknown as any other" do
    damage attach_receipt(@other), "damaged"

    [ entry_receipt_url(@other), entry_receipt_url(@other, download: 1) ].each do |url|
      get url
      assert_response :not_found
    end
  end

  test "shows a small thumbnail of an image" do
    attach_receipt(@entry, "photo_with_location.jpg")

    2.times { get thumbnail_entry_receipt_url(@entry) }

    assert_response :success
    assert_equal "image/webp", response.media_type
    assert_match(/\Ainline; filename="receipt-#{@entry.date.iso8601}-thumbnail\.webp"/, response.headers["Content-Disposition"])
    assert_match "no-store", response.headers["Cache-Control"]
    thumbnail = Vips::Image.new_from_buffer(response.body, "")
    assert_equal [ 180, 240 ], [ thumbnail.width, thumbnail.height ]
    assert_equal 2, stored_files.size
  end

  test "each receipt has its own thumbnail address, or the browser would keep showing the previous one" do
    attach_receipt(@entry)
    first = thumbnail_address
    assert_equal first, thumbnail_address

    upload @entry, "photo_with_location.jpg"
    replaced = thumbnail_address
    perform_enqueued_jobs { delete entry_receipt_url(@entry) }
    upload @entry, "photo_with_location.jpg"

    assert_equal 3, [ first, replaced, thumbnail_address ].uniq.size
    get thumbnail_address
    assert_equal "image/webp", response.media_type
  end

  test "the number in the thumbnail's address doesn't choose the receipt" do
    attach_receipt(@entry, "photo_with_location.jpg")
    other = attach_receipt(@other)
    get thumbnail_entry_receipt_url(@entry)
    own = response.body

    [ other.blob_id, 0, "x", [ 1 ] ].each do |v|
      get thumbnail_entry_receipt_url(@entry, v: v)
      assert_equal own, response.body
      get thumbnail_entry_receipt_url(@other, v: v)
      assert_response :not_found
    end
  end

  test "the thumbnail's size can't be chosen from the URL" do
    attach_receipt(@entry)

    get thumbnail_entry_receipt_url(@entry, resize_to_limit: [ 9000, 9000 ], format: :png)

    assert_equal "image/webp", response.media_type
    assert_equal 240, Vips::Image.new_from_buffer(response.body, "").height
  end

  test "there is no thumbnail for a PDF, an entry without a receipt or a file missing from storage" do
    get thumbnail_entry_receipt_url(@entry)
    assert_response :not_found

    attach_receipt(@entry, "receipt.pdf")
    get thumbnail_entry_receipt_url(@entry)
    assert_response :not_found

    receipt = attach_receipt(@entry)
    ActiveStorage::Blob.service.delete(receipt.key)
    get thumbnail_entry_receipt_url(@entry)
    assert_response :not_found
    assert_empty flash
  end

  test "without libvips an image is offered without a thumbnail" do
    attach_receipt(@entry)

    without_libvips do
      get thumbnail_entry_receipt_url(@entry)
      assert_response :not_found

      get entry_url(@entry)
      assert_select "a", "View receipt"
      assert_select "img[alt=?]", "Receipt thumbnail", count: 0
    end
  end

  test "removes the receipt and its file" do
    attach_receipt(@entry)

    perform_enqueued_jobs { delete entry_receipt_url(@entry) }

    assert_redirected_to entry_url(@entry)
    assert_equal "Receipt removed.", flash[:notice]
    assert_not @entry.reload.receipt.attached?
    assert_empty stored_files
  end

  test "removing a receipt that is already gone is harmless" do
    delete entry_receipt_url(@entry)
    assert_redirected_to entry_url(@entry)
  end

  test "another user's receipt can't be seen, replaced or removed" do
    attach_receipt(@other)

    get entry_receipt_url(@other)
    assert_response :not_found
    get thumbnail_entry_receipt_url(@other)
    assert_response :not_found

    upload @other, "receipt.pdf"
    assert_response :not_found

    delete entry_receipt_url(@other)
    assert_response :not_found
    assert_equal "image/png", @other.reload.receipt.content_type
  end

  test "everything needs a signed-in user" do
    attach_receipt(@entry)
    sign_out

    get entry_receipt_url(@entry)
    assert_redirected_to new_session_url
    get thumbnail_entry_receipt_url(@entry)
    assert_redirected_to new_session_url
    upload @entry, "receipt.pdf"
    assert_redirected_to new_session_url
    delete entry_receipt_url(@entry)
    assert_redirected_to new_session_url
    assert_equal "image/png", @entry.reload.receipt.content_type
  end

  test "Active Storage's own routes don't exist, even with valid signed values" do
    blob = attach_receipt(@entry).blob
    key = ActiveStorage.verifier.generate({ key: blob.key, disposition: "inline", content_type: "image/png", service_name: "test" }, purpose: :blob_key)
    token = ActiveStorage.verifier.generate({ key: "abcdefgh", content_type: "text/plain", content_length: 1, checksum: Digest::MD5.base64digest("x"), service_name: "test" }, purpose: :blob_token)
    variation = ActiveStorage::Variation.encode(resize_to_limit: [ 10, 10 ])
    base = "/rails/active_storage"

    [ "blobs/redirect/#{blob.signed_id}/a.png", "blobs/proxy/#{blob.signed_id}/a.png", "blobs/#{blob.signed_id}/a.png", "disk/#{key}/a.png",
      "representations/redirect/#{blob.signed_id}/#{variation}/a.png", "representations/proxy/#{blob.signed_id}/#{variation}/a.png" ].each do |path|
      get "#{base}/#{path}"
      assert_response :not_found, path
    end
    put "#{base}/disk/#{token}", params: "x", headers: { "Content-Type" => "text/plain" }
    assert_response :not_found
    assert_no_difference("ActiveStorage::Blob.count") do
      post "#{base}/direct_uploads", params: { blob: { filename: "a", byte_size: 1, checksum: "x", content_type: "text/plain" } }
    end
    assert_response :not_found
    assert_empty Rails.application.routes.routes.select { |route| route.path.spec.to_s.include?("active_storage") }
  end

  test "limits how often a user can upload" do
    20.times { post entry_receipt_url(@entry) }
    upload @entry

    assert_redirected_to entry_url(@entry)
    assert_equal "Try again later.", flash[:alert]
    assert_not @entry.reload.receipt.attached?
  end

  test "the log has neither the file's name nor its checksum" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    upload @entry, "receipt.png", as: "maria-silva-nif.png"
    get entry_receipt_url(@entry)

    assert_match "ReceiptsController#create", log.string
    assert_match "Sent data receipt-", log.string
    assert_no_match "maria", log.string
    assert_no_match @entry.reload.receipt.checksum, log.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  test "the entry page offers the receipt and the list marks it without a query per entry" do
    get entry_url(@entry)
    assert_select "form[action=?][enctype=?]", entry_receipt_path(@entry), "multipart/form-data"
    assert_select "a[href=?]", entry_receipt_path(@entry), count: 0

    attach_receipt(@entry)
    get entry_url(@entry)
    assert_select "a[href=?][data-turbo=false]", entry_receipt_path(@entry), "View receipt"
    assert_select "a[href=?] img[src=?][alt=?]", entry_receipt_path(@entry), thumbnail_entry_receipt_path(@entry, v: @entry.receipt.blob_id), "Receipt thumbnail"
    assert_select "a[href=?][data-turbo=false]", entry_receipt_path(@entry, download: 1), "Download"

    get entries_url
    assert_select "#entry_#{@entry.id} a[href=?]", entry_receipt_path(@entry), "Receipt"
    queries = capture_queries { get entries_url }
    assert_equal 1, queries.grep(/active_storage_attachments/).size

    attach_receipt(@entry, "receipt.pdf")
    get entry_url(@entry)
    assert_select "img[alt=?]", "Receipt thumbnail", count: 0
  end

  private
    def thumbnail_address
      get entry_url(@entry)
      css_select("img[alt='Receipt thumbnail']").sole["src"]
    end

    def damage(receipt, content)
      File.binwrite(receipt.service.path_for(receipt.key), content)
    end

    def upload(entry, name = "receipt.png", as: name)
      file = Rack::Test::UploadedFile.new(file_fixture("receipts/#{name}"), "image/png", true, original_filename: as)
      post entry_receipt_url(entry), params: { file: file }
    end

    def capture_queries(&block)
      queries = []
      ActiveSupport::Notifications.subscribed(->(*, payload) { queries << payload[:sql] }, "sql.active_record", &block)
      queries
    end
end
