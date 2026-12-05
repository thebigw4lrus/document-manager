module Documents
  class Pipeline
    def initialize(ledger: Ledger::Client.new, payments: Payments::Client.new, identification: Identification::Client.new)
      @ledger = ledger
      @payments = payments
      @identification = identification
    end

    def submit(customer:, upload:)
      outcome = nil
      Document.transaction do
        if QueueCapacity.reserve[:status] == "busy"
          outcome = { status: "busy" }
          next
        end

        allowance = Allowance.consume(customer_id: customer.id)
        unless allowance[:status] == "allowed"
          outcome = allowance
          next
        end

        document = Document.new(customer_id: customer.id, status: "received")
        document.pdf.attach(io: upload, filename: upload.original_filename, content_type: upload.content_type, key: "#{customer.id}/#{SecureRandom.uuid}")
        unless document.save
          outcome = { status: "invalid", errors: document.errors.full_messages }
          next
        end

        document.update!(status: "identifying")
        IdentifyDocumentJob.perform_later(document.id)
        outcome = { status: "identifying", document: document }
      end
      outcome
    end

    def apply_identification(document, result)
      wallet = @ledger.balance(customer_id: document.customer_id)
      if uncertain?(result, wallet[:currency])
        document.update!(status: "needs_kind")
        return document
      end

      document.update!(
        kind: result[:kind],
        amount_cents: result[:amount_cents],
        currency: result[:currency],
        invoice_date: result[:invoice_date],
        status: "matching"
      )
      apply_match(document)
    end

    def resolve_kind(document, kind:, amount_cents:, currency:, invoice_date:)
      Document.transaction do
        document.lock!
        return { status: "rejected" } unless kind_change_allowed?(document)
        return { status: "needs_kind", document: document } if kind.blank? || amount_cents.blank? || currency.blank? || invoice_date.blank?

        wallet = @ledger.balance(customer_id: document.customer_id)
        if currency != wallet[:currency]
          document.update!(status: "needs_kind", kind: nil, amount_cents: nil, currency: nil, invoice_date: nil, match_transaction_id: nil, wallet_short: false)
          return { status: "needs_kind", document: document }
        end

        @ledger.release(document_id: document.id)
        document.update!(
          kind: kind,
          amount_cents: amount_cents,
          currency: currency,
          invoice_date: invoice_date,
          match_transaction_id: nil,
          status: "matching"
        )
        apply_match(document)
      end
      { status: document.reload.status, document: document }
    end

    def close(document)
      Document.transaction do
        document.lock!
        return { status: "rejected" } unless document.needs_kind?

        document.update!(status: "closed", wallet_short: false)
      end
      { status: "closed", document: document }
    end

    def try_match(document, transaction_id:)
      Document.transaction do
        document.lock!
        return { status: "rejected" } unless document.payable? || document.unmatched?

        result = @ledger.link(
          customer_id: document.customer_id,
          document_id: document.id,
          transaction_id: transaction_id,
          amount_cents: document.amount_cents,
          currency: document.currency,
          direction: document.direction,
          invoice_date: document.invoice_date
        )
        document.update!(status: "matched", match_transaction_id: transaction_id, wallet_short: false) if result[:status] == "linked"
        result
      end
    end

    def pay(document, idempotency_key:)
      Document.transaction do
        document.lock!
        if document.paying? && document.idempotency_key == idempotency_key
          return { status: "paying", document: document }
        end
        return { status: "rejected" } unless document.payable? && document.supplier?

        document.update!(
          status: "paying",
          idempotency_key: idempotency_key,
          payment_id: nil,
          send_attempt: 0,
          last_send_outcome: nil,
          wallet_short: false
        )
        PaymentSequenceJob.perform_later(document.id)
      end
      { status: "paying", document: document }
    end

    def run_payment(document)
      document.reload
      return unless document.paying?

      if document.payment_id.blank?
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

      loop do
        document.reload
        attempt = document.send_attempt
        outcome = document.last_send_outcome.presence || @payments.send(
          payment_id: document.payment_id,
          attempt: attempt,
          amount_cents: document.amount_cents,
          currency: document.currency
        )
        document.update!(last_send_outcome: outcome)

        if outcome == "succeeded"
          settled = @ledger.settle(payment_id: document.payment_id)
          document.update!(status: "matched", match_transaction_id: settled[:transaction_id], wallet_short: false)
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

    def candidates_for(document)
      return [] unless document.payable? || document.unmatched?

      @ledger.candidates(
        customer_id: document.customer_id,
        amount_cents: document.amount_cents,
        currency: document.currency,
        direction: document.direction,
        invoice_date: document.invoice_date
      )
    end

    private
      def apply_match(document)
        result = @ledger.match(
          customer_id: document.customer_id,
          document_id: document.id,
          amount_cents: document.amount_cents,
          currency: document.currency,
          direction: document.direction,
          invoice_date: document.invoice_date
        )
        if result[:transaction_id]
          document.update!(status: "matched", match_transaction_id: result[:transaction_id], wallet_short: false)
        elsif document.supplier?
          document.update!(status: "payable", match_transaction_id: nil, wallet_short: false)
        else
          document.update!(status: "unmatched", match_transaction_id: nil, wallet_short: false)
        end
        document
      end

      def uncertain?(result, wallet_currency)
        result[:kind] == "uncertain" || result[:kind].blank? || result[:amount_cents].nil? || result[:currency].blank? || result[:invoice_date].nil? || result[:currency] != wallet_currency
      end

      def kind_change_allowed?(document)
        return false if document.paying? || document.closed? || document.payment_succeeded?
        document.needs_kind? || document.matched? || document.unmatched? || document.payable?
      end
  end
end
