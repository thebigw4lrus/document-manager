class ApplicationController < ActionController::Base
  include Authentication
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  helper_method :current_customer

  private
    def current_customer
      Current.user&.customer
    end

    def assign_document_back
      candidate = acceptable_back_path(request.referrer, list_back_paths)
      session[:document_back] = candidate if candidate
      stored = session[:document_back]
      stored = nil unless stored.present? && list_back_paths.include?(stored)
      @back_path = stored || documents_path
    end

    def assign_account_back(fallback)
      candidate = acceptable_back_path(request.referrer, account_back_paths)
      candidate = nil if current_account_form?(candidate)
      @back_path = candidate || fallback
    end

    def list_back_paths
      [ documents_path, transactions_path, root_path ].uniq
    end

    def account_back_paths
      [ new_session_path, new_registration_path, new_password_path ]
    end

    def acceptable_back_path(url, allowed)
      path = safe_app_path(url)
      return if path.blank? || path == request.path
      return unless allowed.include?(path)

      path
    end

    def safe_app_path(url)
      uri = URI.parse(url.to_s)
      return if uri.host.present? && !same_host?(uri)

      path = uri.path.to_s
      return if path.empty? || !path.start_with?("/") || path.start_with?("//") || path.include?("\\")

      path
    rescue URI::InvalidURIError, ArgumentError
      nil
    end

    def same_host?(uri)
      uri.host == request.host && (uri.port.nil? || uri.port == request.port)
    end

    def current_account_form?(path)
      return false if path.blank?

      case controller_path
      when "registrations"
        path == new_registration_path || path == registration_path
      when "sessions"
        path == new_session_path || path == session_path
      when "passwords"
        path == new_password_path || path == passwords_path || path.match?(%r{\A/passwords/})
      else
        false
      end
    end

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes
end
