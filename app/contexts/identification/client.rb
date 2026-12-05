module Identification
  class Client
    def identify(document_id:, customer_id:, file_ref:)
      { kind: "uncertain", amount_cents: nil, currency: nil, invoice_date: nil }
    end
  end
end
