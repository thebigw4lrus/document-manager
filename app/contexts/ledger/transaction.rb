module Ledger
  class Transaction < ApplicationRecord
    belongs_to :wallet

    scope :unlinked, -> { where(document_id: nil) }
  end
end
