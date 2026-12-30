# Between the password (or an emailed link) and the second factor, the user is "pending":
# identified in the encrypted Rails session but without an app session, so nothing else
# in the app is reachable. The pending state is short-lived and allows a few code attempts.
module PendingTwoFactor
  extend ActiveSupport::Concern

  PENDING_TIMEOUT = 5.minutes
  MAX_CODE_ATTEMPTS = 5

  included { helper_method :pending_two_factor_user }

  private
    def begin_two_factor_for(user)
      session[:pending_two_factor] = { "user_id" => user.id, "started_at" => Time.current.to_i, "attempts" => 0, "stamp" => user.credentials_stamp }
      redirect_to user.two_factor_enabled? ? new_two_factor_challenge_path : new_two_factor_setup_path
    end

    def pending_two_factor_user
      @pending_two_factor_user ||= begin
        pending = session[:pending_two_factor]
        user = User.find_by(id: pending["user_id"]) if pending && pending["started_at"] > PENDING_TIMEOUT.ago.to_i
        # A password reset or a new authenticator also ends the sign ins that were halfway
        user if user && user.credentials_stamp == pending["stamp"]
      end
    end

    def require_pending_two_factor_user
      return if pending_two_factor_user

      clear_pending_two_factor
      # Going back right after signing in asks for this page again
      return redirect_to root_path if authenticated?

      redirect_to new_session_path, alert: "Please sign in again."
    end

    # Returns true once the attempts are used up, after clearing the pending state
    def record_failed_code_attempt
      session[:pending_two_factor]["attempts"] += 1
      return false if session[:pending_two_factor]["attempts"] < MAX_CODE_ATTEMPTS

      clear_pending_two_factor
      true
    end

    def complete_two_factor_sign_in
      user = pending_two_factor_user
      clear_pending_two_factor
      start_new_session_for user
    end

    def clear_pending_two_factor
      session.delete(:pending_two_factor)
      @pending_two_factor_user = nil
    end

    def pending_two_factor_rate_limit_key
      session.dig(:pending_two_factor, "user_id").to_s
    end
end
