module Ledger
  class Transaction < ApplicationRecord
    belongs_to :wallet

    scope :unlinked, -> { where(document_id: nil) }

    def fits_invoice?(amount_cents:, currency:, direction:, occurred_on:)
      document_id.nil? && self.amount_cents == amount_cents && self.currency == currency && self.direction == direction && self.occurred_on == occurred_on
    end
  end
end
