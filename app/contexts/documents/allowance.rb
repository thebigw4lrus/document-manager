module Documents
  class Allowance < ApplicationRecord
    def self.consume(customer_id:)
      transaction do
        row = lock.find_by(customer_id: customer_id) || create!(customer_id: customer_id, window_started_at: Time.current, request_count: 0)
        row.lock!
        row.consume_or_limit
      end
    end

    def consume_or_limit
      reset_window
      if request_count >= HOURLY_SUBMIT_LIMIT
        return { status: "limited", reset_at: reset_at }
      end

      update!(request_count: request_count + 1)
      { status: "allowed", reset_at: reset_at }
    end

    def reset_at
      window_started_at + 1.hour
    end

    private
      def reset_window
        return if window_started_at > 1.hour.ago

        self.window_started_at = Time.current
        self.request_count = 0
      end
  end
end
