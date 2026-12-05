module Ledger
  class Entry < ApplicationRecord
    belongs_to :wallet

    def readonly?
      persisted?
    end
  end
end
