module Ledger
  class Wallet < ApplicationRecord
    has_many :entries, dependent: :restrict_with_exception
    has_many :transactions, dependent: :restrict_with_exception
    has_many :payments, dependent: :restrict_with_exception

    validates :currency, presence: true
    validates :balance_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  end
end
