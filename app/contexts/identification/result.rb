module Identification
  class Result < ApplicationRecord
    KINDS = %w[supplier_invoice client_invoice uncertain].freeze

    validates :kind, inclusion: { in: KINDS }
  end
end
