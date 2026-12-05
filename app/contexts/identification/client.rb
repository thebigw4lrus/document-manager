module Identification
  class Client
    def identify(document_id:, customer_id:, file_ref:)
      stored = Result.find_by(document_id: document_id)
      return snapshot(stored) if stored

      facts = read_file(customer_id, file_ref)
      result = Result.create!(
        document_id: document_id,
        customer_id: customer_id,
        kind: facts[:kind],
        amount_cents: facts[:amount_cents],
        currency: facts[:currency],
        invoice_date: facts[:invoice_date],
        excerpt: facts[:excerpt]
      )
      snapshot(result)
    end

    private
      def read_file(customer_id, file_ref)
        name = Customer.find(customer_id).name
        blob = ActiveStorage::Blob.find_by(key: file_ref)
        return uncertain unless blob

        blob.open do |file|
          Extractor.new.extract(file.path, freelancer_name: name)
        end
      rescue StandardError
        uncertain
      end

      def snapshot(result)
        { kind: result.kind, amount_cents: result.amount_cents, currency: result.currency, invoice_date: result.invoice_date }
      end

      def uncertain
        { kind: "uncertain", amount_cents: nil, currency: nil, invoice_date: nil, excerpt: nil }
      end
  end
end
