class PasswordsController < ApplicationController
  allow_unauthenticated_access
  before_action :set_user_by_token, only: %i[ edit update ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_password_path, alert: "Try again later." }
  # Stops anyone from flooding one person's inbox with reset emails.
  rate_limit to: 5, within: 15.minutes, only: :create, name: "per-account", by: -> { normalized_email_param },
    with: -> { redirect_to new_password_path, alert: "Try again later." }

  def new
  end

  def create
    if user = User.find_by(email_address: params.expect(:email_address))
      PasswordsMailer.reset(user).deliver_later
    end

    redirect_to new_session_path, notice: "Password reset instructions sent (if user with that email address exists)."
  end

  def edit
  end

  def update
    # has_secure_password ignores a blank password and permit drops a list or a hash, so update would "succeed" without changing it
    if !params[:password].is_a?(String) || params[:password].blank?
      redirect_to edit_password_path(token: params[:token]), alert: "Password can't be blank."
    elsif reset_password
      redirect_to new_session_path, notice: "Password has been reset."
    elsif @user.errors.any?
      redirect_to edit_password_path(token: params[:token]), alert: @user.errors.full_messages.to_sentence
    else
      reject_link
    end
  end

  private
    # Together, so a new password never leaves the old sessions open.
    # The salt is what ties the link to the password: compared under the lock, so of two simultaneous resets only the first counts.
    def reset_password
      checked = @user.password_salt
      @user.with_lock do
        next unless @user.password_salt == checked

        @user.update(params.permit(:password, :password_confirmation)) && @user.sessions.destroy_all
      end
    end

    def set_user_by_token
      @user = User.find_by_password_reset_token!(params[:token].to_s)
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      reject_link
    end

    def reject_link
      redirect_to new_password_path, alert: "Password reset link is invalid or has expired."
    end
end
