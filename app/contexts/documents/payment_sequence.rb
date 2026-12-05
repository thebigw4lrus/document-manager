module Documents
  class PaymentSequence
    def initialize(ledger:, payments:)
      @ledger = ledger
      @payments = payments
    end

    def run(document)
      document.reload
      return unless document.paying?
      return :payable if reserve(document) == :payable

      loop do
        document.reload
        attempt = document.send_attempt
        outcome = send_attempt(document, attempt)
        document.update!(last_send_outcome: outcome)

        if outcome == "succeeded"
          settled = @ledger.settle(payment_id: document.payment_id)
          document.matched_to!(settled[:transaction_id])
          return :matched
        end

        if attempt >= 3
          @ledger.refund(payment_id: document.payment_id)
          document.update!(status: "payable", payment_id: nil, idempotency_key: nil, send_attempt: 0, last_send_outcome: nil, wallet_short: false)
          return :payable
        end

        document.update!(send_attempt: attempt + 1, last_send_outcome: nil)
      end
    end

    private
      def reserve(document)
        return if document.payment_id.present?

        result = @ledger.debit(
          customer_id: document.customer_id,
          document_id: document.id,
          amount_cents: document.amount_cents,
          currency: document.currency,
          idempotency_key: document.idempotency_key
        )
        if result[:status] == "refused"
          document.update!(status: "payable", idempotency_key: nil, wallet_short: true)
          return :payable
        end

        document.update!(payment_id: result[:payment_id], send_attempt: 1, last_send_outcome: nil)
      end

      def send_attempt(document, attempt)
        document.last_send_outcome.presence || @payments.send(
          payment_id: document.payment_id,
          attempt: attempt,
          amount_cents: document.amount_cents,
          currency: document.currency
        )
      end
  end
end
