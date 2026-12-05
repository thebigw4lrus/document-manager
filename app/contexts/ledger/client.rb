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

    def transactions(customer_id:)
      wallet = Wallet.find_by(customer_id: customer_id)
      return [] unless wallet

      Transaction.where(wallet_id: wallet.id).order(occurred_on: :desc, created_at: :desc).map do |txn|
        {
          id: txn.id,
          amount_cents: txn.amount_cents,
          currency: txn.currency,
          direction: txn.direction,
          occurred_on: txn.occurred_on,
          document_id: txn.document_id
        }
      end
    end

    def record_transaction(customer_id:, amount_cents:, currency:, direction:, occurred_on:)
      wallet = Wallet.find_by!(customer_id: customer_id)
      return { status: "rejected" } unless wallet.currency == currency && amount_cents.to_i.positive?
      return { status: "rejected" } unless %w[inflow outflow].include?(direction)

      signed = direction == "inflow" ? amount_cents : -amount_cents
      recorded = nil
      Wallet.transaction do
        wallet.lock!
        if wallet.balance_cents + signed < 0
          recorded = { status: "rejected" }
          next
        end

        txn = Transaction.create!(wallet: wallet, amount_cents: amount_cents, currency: currency, direction: direction, occurred_on: occurred_on)
        post_entry(wallet, signed, direction, nil)
        recorded = { status: "recorded", transaction_id: txn.id }
      end
      recorded
    end

    def match(customer_id:, document_id:, amount_cents:, currency:, direction:, invoice_date:)
      wallet = Wallet.find_by!(customer_id: customer_id)
      return { transaction_id: nil } unless wallet.currency == currency

      matched = nil
      Transaction.transaction do
        release(document_id: document_id)
        rows = candidates_scope(wallet, amount_cents, currency, direction, invoice_date).lock.to_a
        if rows.one?
          rows.first.update!(document_id: document_id)
          matched = rows.first.id
        end
      end
      { transaction_id: matched }
    end

    def candidates(customer_id:, amount_cents:, currency:, direction:, invoice_date:)
      wallet = Wallet.find_by!(customer_id: customer_id)
      candidates_scope(wallet, amount_cents, currency, direction, invoice_date).map do |txn|
        { id: txn.id, amount_cents: txn.amount_cents, currency: txn.currency, direction: txn.direction, occurred_on: txn.occurred_on }
      end
    end

    def link(customer_id:, document_id:, transaction_id:, amount_cents:, currency:, direction:, invoice_date:)
      wallet = Wallet.find_by!(customer_id: customer_id)
      linked = false
      Transaction.transaction do
        txn = Transaction.lock.find_by(id: transaction_id, wallet_id: wallet.id)
        fits = txn && txn.document_id.nil? && txn.amount_cents == amount_cents && txn.currency == currency && txn.direction == direction && txn.occurred_on == invoice_date
        if fits
          txn.update!(document_id: document_id)
          linked = true
        end
      end
      { status: linked ? "linked" : "rejected" }
    rescue ActiveRecord::RecordNotUnique
      { status: "rejected" }
    end

    def release(document_id:)
      Transaction.transaction do
        Transaction.where(document_id: document_id).order(:id).lock.each do |txn|
          next if Payment.exists?(transaction_id: txn.id, status: "succeeded")

          txn.update!(document_id: nil)
        end
      end
      { status: "released" }
    end

    def debit(customer_id:, document_id:, amount_cents:, currency:, idempotency_key:)
      wallet = Wallet.find_by!(customer_id: customer_id)
      result = { status: "refused" }
      Wallet.transaction do
        wallet.lock!
        existing = Payment.find_by(wallet_id: wallet.id, idempotency_key: idempotency_key)
        if existing
          result = { status: "debited", payment_id: existing.id }
          next
        end
        if Payment.exists?(document_id: document_id, status: "debited") || wallet.currency != currency || wallet.balance_cents < amount_cents
          next
        end

        payment = Payment.create!(wallet: wallet, document_id: document_id, idempotency_key: idempotency_key, amount_cents: amount_cents, currency: currency, status: "debited")
        post_entry(wallet, -amount_cents, "debit", payment.id)
        result = { status: "debited", payment_id: payment.id }
      end
      result
    end

    def settle(payment_id:)
      payment = Payment.find(payment_id)
      result = nil
      Wallet.transaction do
        Wallet.lock.find(payment.wallet_id)
        payment.reload
        if payment.status != "debited"
          result = finished(payment)
          next
        end

        txn = Transaction.create!(
          wallet_id: payment.wallet_id,
          document_id: payment.document_id,
          amount_cents: payment.amount_cents,
          currency: payment.currency,
          direction: "outflow",
          occurred_on: Date.current
        )
        payment.update!(status: "succeeded", transaction_id: txn.id)
        result = { status: "succeeded", transaction_id: txn.id }
      end
      result
    end

    def refund(payment_id:)
      payment = Payment.find(payment_id)
      result = nil
      Wallet.transaction do
        wallet = Wallet.lock.find(payment.wallet_id)
        payment.reload
        if payment.status != "debited"
          result = { status: payment.status == "refunded" ? "refunded" : payment.status }
          next
        end

        post_entry(wallet, payment.amount_cents, "credit", payment.id)
        payment.update!(status: "refunded")
        result = { status: "refunded" }
      end
      result
    end

    private
      def candidates_scope(wallet, amount_cents, currency, direction, invoice_date)
        Transaction.unlinked.where(wallet_id: wallet.id, amount_cents: amount_cents, currency: currency, direction: direction, occurred_on: invoice_date).order(:id)
      end

      def post_entry(wallet, signed_cents, kind, payment_id)
        Entry.create!(wallet: wallet, payment_id: payment_id, amount_cents: signed_cents, kind: kind)
        wallet.update!(balance_cents: wallet.balance_cents + signed_cents)
      end

      def finished(payment)
        if payment.status == "succeeded"
          { status: "succeeded", transaction_id: payment.transaction_id }
        else
          { status: payment.status }
        end
      end
  end
end
