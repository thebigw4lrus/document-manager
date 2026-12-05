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

    def matched_to!(transaction_id)
      update!(status: "matched", match_transaction_id: transaction_id, wallet_short: false)
    end

    private
      def acceptable_pdf
        errors.add(:pdf, "is required") and return unless pdf.attached?
        errors.add(:pdf, "must be a PDF") unless pdf.content_type == "application/pdf"
        errors.add(:pdf, "must be 10 MB or smaller") if pdf.byte_size > MAX_PDF_BYTES
      end
  end
end
