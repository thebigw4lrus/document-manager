module Ledger
  class Client
    def open_wallet(customer_id:)
      wallet = Wallet.find_by(customer_id: customer_id)
      return wallet.id if wallet

      Wallet.create!(customer_id: customer_id, currency: CURRENCY, balance_cents: 0).id
    end

    def balance(customer_id:)
      wallet = Wallet.find_by!(customer_id: customer_id)
      { amount_cents: wallet.balance_cents, currency: wallet.currency }
    end

    def match(customer_id:, document_id:, amount_cents:, currency:, direction:, invoice_date:)
      { transaction_id: nil }
    end

    def candidates(customer_id:, amount_cents:, currency:, direction:, invoice_date:)
      []
    end

    def link(customer_id:, document_id:, transaction_id:, amount_cents:, currency:, direction:, invoice_date:)
      { status: "rejected" }
    end

    def release(document_id:)
      { status: "released" }
    end

    def debit(customer_id:, document_id:, amount_cents:, currency:, idempotency_key:)
      { status: "debited", payment_id: SecureRandom.uuid }
    end

    def settle(payment_id:)
      { status: "succeeded", transaction_id: SecureRandom.uuid }
    end

    def refund(payment_id:)
      { status: "refunded" }
    end
  end
end
