module Ledger
  class Payment < ApplicationRecord
    belongs_to :wallet

    STATUSES = %w[debited succeeded refunded].freeze

    validates :status, inclusion: { in: STATUSES }
  end
end
