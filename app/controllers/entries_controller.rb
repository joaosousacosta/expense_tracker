class EntriesController < ApplicationController
  include EntryParams
  include MonthParam

  before_action :set_entry, only: %i[ show edit update destroy ]

  # GET /entries or /entries.json or /entries.csv
  def index
    @entries = Current.user.entries.in_month(month_param).includes(:category, :receipt_attachment).order(date: :desc)

    respond_to do |format|
      format.html
      format.json
      format.csv do
        filename = month_param ? "entries-#{month_param}.csv" : "entries.csv"
        send_data Entry.to_csv(@entries), filename: filename, type: "text/csv"
      end
    end
  end

  # GET /entries/1 or /entries/1.json
  def show
    # Cancelling an inline edit loads the entry back into its row's frame
    render @entry if turbo_frame_request?
  end

  # GET /entries/new
  def new
    @entry = Entry.new
  end

  # GET /entries/1/edit
  def edit
  end

  # POST /entries or /entries.json
  def create
    @entry = Entry.new(entry_params)

    respond_to do |format|
      if @entry.save
        format.html { redirect_to @entry, notice: "Entry was successfully created." }
        format.json { render :show, status: :created, location: @entry }
      else
        format.html { render :new, status: :unprocessable_content }
        format.json { render json: @entry.errors, status: :unprocessable_content }
      end
    end
  end

  # PATCH/PUT /entries/1 or /entries/1.json
  def update
    respond_to do |format|
      if @entry.update(entry_params)
        # Only for the list's rows: the full page's form accepts streams too, and has to redirect
        format.turbo_stream if turbo_frame_request? && !in_listed_month?
        format.html do
          if turbo_frame_request?
            render @entry
          else
            redirect_to @entry, notice: "Entry was successfully updated.", status: :see_other
          end
        end
        format.json { render :show, status: :ok, location: @entry }
      else
        format.html { render :edit, status: :unprocessable_content }
        format.json { render json: @entry.errors, status: :unprocessable_content }
      end
    end
  end

  # DELETE /entries/1 or /entries/1.json
  def destroy
    @entry.destroy!

    # Only the list's rows sit in a frame, so the show page's delete button still redirects
    if turbo_frame_request?
      render turbo_stream: [ helpers.turbo_stream_action_tag(:clear_cache), turbo_stream.remove(@entry) ]
      return
    end

    respond_to do |format|
      format.html { redirect_to entries_path, notice: "Entry was successfully destroyed.", status: :see_other }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_entry
      @entry = Current.user.entries.find(params.expect(:id))
    end

    def in_listed_month?
      Current.user.entries.in_month(month_param).exists?(@entry.id)
    end
end
