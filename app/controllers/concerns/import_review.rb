# Shared by the controllers that review an import before it is confirmed
module ImportReview
  extend ActiveSupport::Concern

  included do
    before_action :set_import
  end

  private
    def set_import
      @import = Current.user.imports.live.find(params.expect(:import_id))
    end

    # Holds the import's lock. The mapping is checked inside it: another tab may have changed the header row.
    def with_mapped_import
      @import.with_live_lock do
        next redirect_to(@import, alert: "Choose the columns first.", status: :see_other) unless @import.mapped?

        yield
      end
    end

    def back_to_preview(**flash)
      redirect_to import_path(@import, helpers.preview_position), status: :see_other, **flash
    end
end
