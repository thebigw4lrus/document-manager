module Documents
  class Document < ApplicationRecord
    KINDS = %w[supplier_invoice client_invoice].freeze
    MAX_PDF_BYTES = 10.megabytes

    has_one_attached :pdf

    enum :status, {
      received: "received",
      identifying: "identifying",
      needs_kind: "needs_kind",
      matching: "matching",
      matched: "matched",
      payable: "payable",
      unmatched: "unmatched",
      paying: "paying",
      closed: "closed"
    }, validate: true

    monetize :amount_cents, as: :amount, with_model_currency: :currency, allow_nil: true

    validates :customer_id, presence: true
    validates :kind, inclusion: { in: KINDS }, allow_nil: true
    validate :acceptable_pdf

    def supplier?
      kind == "supplier_invoice"
    end

    def direction
      supplier? ? "outflow" : "inflow"
    end

    def file_ref
      pdf.blob&.key
    end

    def payment_succeeded?
      matched? && payment_id.present?
    end

    def mark_identifying!
      update!(status: "identifying")
    end

    def mark_needs_kind!
      update!(status: "needs_kind")
    end

    def record_facts!(kind:, amount_cents:, currency:, invoice_date:)
      update!(kind: kind, amount_cents: amount_cents, currency: currency, invoice_date: invoice_date, status: "matching")
    end

    def clear_for_kind!
      update!(status: "needs_kind", kind: nil, amount_cents: nil, currency: nil, invoice_date: nil, match_transaction_id: nil, wallet_short: false)
    end

    def begin_matching!(kind:, amount_cents:, currency:, invoice_date:)
      update!(kind: kind, amount_cents: amount_cents, currency: currency, invoice_date: invoice_date, match_transaction_id: nil, status: "matching")
    end

    def matched_to!(transaction_id)
      update!(status: "matched", match_transaction_id: transaction_id, wallet_short: false)
    end

    def mark_payable!
      update!(status: "payable", match_transaction_id: nil, wallet_short: false)
    end

    def mark_unmatched!
      update!(status: "unmatched", match_transaction_id: nil, wallet_short: false)
    end

    def close_file!
      update!(status: "closed", wallet_short: false)
    end

    def mark_paying!(idempotency_key:)
      update!(status: "paying", idempotency_key: idempotency_key, payment_id: nil, send_attempt: 0, last_send_outcome: nil, wallet_short: false)
    end

    def refuse_for_funds!
      update!(status: "payable", idempotency_key: nil, wallet_short: true)
    end

    def return_to_payable!
      update!(status: "payable", payment_id: nil, idempotency_key: nil, send_attempt: 0, last_send_outcome: nil, wallet_short: false)
    end

    private
      def acceptable_pdf
        errors.add(:pdf, "is required") and return unless pdf.attached?
        errors.add(:pdf, "must be a PDF") unless pdf.content_type == "application/pdf"
        errors.add(:pdf, "must be 10 MB or smaller") if pdf.byte_size > MAX_PDF_BYTES
      end
  end
end
