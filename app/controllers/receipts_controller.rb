# The only way to a receipt: Active Storage's own routes are off (config/application.rb), as they serve a file
# to anyone who has its URL.
class ReceiptsController < ApplicationController
  before_action :set_entry
  rate_limit to: 20, within: 10.minutes, only: :create, by: -> { Current.user.id }, with: -> { redirect_to entry_path(@entry), alert: "Try again later." }

  def show
    receipt = @entry.receipt
    return redirect_to @entry, alert: "This entry has no receipt." unless receipt.attached?

    # A damaged file can still be downloaded, as it may be the only copy
    send_receipt receipt, name: "receipt-#{@entry.date.iso8601}", disposition: params[:download] ? :attachment : :inline, verify: !params[:download]
  rescue ActiveStorage::FileNotFoundError
    redirect_to @entry, alert: "The receipt's file is missing. Attach it again or remove the receipt."
  rescue ActiveStorage::IntegrityError
    redirect_to @entry, alert: "The receipt's file is damaged. Download it to keep what is left, then attach it again or remove the receipt."
  end

  # Made on the first request and kept with the receipt
  def thumbnail
    return head :not_found unless @entry.receipt_thumbnail?

    send_receipt @entry.receipt.variant(:thumbnail).processed.image, name: "receipt-#{@entry.date.iso8601}-thumbnail", disposition: :inline
  rescue ActiveStorage::FileNotFoundError, ActiveStorage::IntegrityError
    # Asked for by an <img>, which would use up a message without showing it
    head :not_found
  end

  def create
    Entry::Receipt.attach(@entry, params[:file])
    redirect_to @entry, notice: "Receipt attached.", status: :see_other
  rescue Entry::Receipt::Error => error
    redirect_to @entry, alert: error.message, status: :see_other
  end

  def destroy
    @entry.receipt.purge_later
    redirect_to @entry, notice: "Receipt removed.", status: :see_other
  end

  private
    def set_entry
      @entry = Current.user.entries.find(params.expect(:entry_id))
    end

    def send_receipt(file, name:, disposition:, verify: false)
      no_store
      content = file.download
      raise ActiveStorage::IntegrityError if verify && OpenSSL::Digest::MD5.base64digest(content) != file.checksum

      send_data content, type: file.content_type, disposition: disposition, filename: "#{name}.#{file.filename.extension}"
    end
end
