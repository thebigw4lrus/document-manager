module Payments
  class Client
    class << self
      attr_accessor :scripted_outcomes
    end

    def send(payment_id:, attempt:, amount_cents:, currency:)
      existing = Attempt.find_by(payment_id: payment_id, attempt: attempt)
      return existing.outcome if existing

      outcome = self.class.scripted_outcomes&.shift
      outcome = %w[succeeded failed].sample if outcome.nil?
      Attempt.create!(payment_id: payment_id, attempt: attempt, amount_cents: amount_cents, currency: currency, outcome: outcome, created_at: Time.current)
      outcome
    rescue ActiveRecord::RecordNotUnique
      Attempt.find_by!(payment_id: payment_id, attempt: attempt).outcome
    end
  end
end
