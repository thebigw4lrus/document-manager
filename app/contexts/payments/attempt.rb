module Payments
  class Attempt < ApplicationRecord
    OUTCOMES = %w[succeeded failed].freeze

    validates :outcome, inclusion: { in: OUTCOMES }
  end
end
