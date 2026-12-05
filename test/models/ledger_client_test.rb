require "test_helper"

class LedgerClientTest < ActiveSupport::TestCase
  setup do
    @customer = create_customer
    @ledger = Ledger::Client.new
    @date = Date.new(2026, 4, 2)
  end

  test "transactions lists every movement and the document it is linked to" do
    inflow = record(5_000, "inflow")
    outflow = record(5_000, "outflow")
    document_id = SecureRandom.uuid
    @ledger.link(customer_id: @customer.id, document_id: document_id, transaction_id: outflow, amount_cents: 5_000, currency: "EUR", direction: "outflow", invoice_date: @date)

    rows = @ledger.transactions(customer_id: @customer.id)

    assert_equal [ outflow, inflow ], rows.first(2).map { |row| row[:id] }
    assert_equal document_id, rows.first[:document_id]
    assert_nil rows.second[:document_id]
    assert_nil rows.third[:document_id]
    assert_equal [], @ledger.transactions(customer_id: SecureRandom.uuid)
  end

  test "an inflow raises the balance by that many cents" do
    result = @ledger.record_transaction(customer_id: @customer.id, amount_cents: 10_000, currency: "EUR", direction: "inflow", occurred_on: @date)

    assert_equal "recorded", result[:status]
    assert_equal 10_000, @ledger.balance(customer_id: @customer.id)[:amount_cents]
    assert_equal 10_000, Ledger::Entry.sum(:amount_cents)
  end

  test "one fitting transaction is linked and several are not" do
    one = record(5_000, "outflow")
    matched = @ledger.match(customer_id: @customer.id, document_id: SecureRandom.uuid, amount_cents: 5_000, currency: "EUR", direction: "outflow", invoice_date: @date)
    assert_equal one, matched[:transaction_id]

    record(8_000, "outflow")
    record(8_000, "outflow")
    document_id = SecureRandom.uuid
    none = @ledger.match(customer_id: @customer.id, document_id: document_id, amount_cents: 8_000, currency: "EUR", direction: "outflow", invoice_date: @date)
    assert_nil none[:transaction_id]
    assert_equal 2, @ledger.candidates(customer_id: @customer.id, amount_cents: 8_000, currency: "EUR", direction: "outflow", invoice_date: @date).size
    assert_equal 0, Ledger::Transaction.where(document_id: document_id).count
  end

  test "link checks the rules again and rejects a taken transaction" do
    txn = record(5_000, "outflow")
    document_id = SecureRandom.uuid
    assert_equal "linked", @ledger.link(customer_id: @customer.id, document_id: document_id, transaction_id: txn, amount_cents: 5_000, currency: "EUR", direction: "outflow", invoice_date: @date)[:status]
    assert_equal "rejected", @ledger.link(customer_id: @customer.id, document_id: SecureRandom.uuid, transaction_id: txn, amount_cents: 5_000, currency: "EUR", direction: "outflow", invoice_date: @date)[:status]
    assert_equal "rejected", @ledger.link(customer_id: @customer.id, document_id: SecureRandom.uuid, transaction_id: txn, amount_cents: 1, currency: "EUR", direction: "outflow", invoice_date: @date)[:status]
  end

  test "debit is refused without a write when the wallet is short" do
    assert_no_difference [ -> { Ledger::Payment.count }, -> { Ledger::Entry.count } ] do
      result = @ledger.debit(customer_id: @customer.id, document_id: SecureRandom.uuid, amount_cents: 100, currency: "EUR", idempotency_key: "short")
      assert_equal "refused", result[:status]
    end
    assert_equal 0, @ledger.balance(customer_id: @customer.id)[:amount_cents]
  end

  test "the same idempotency key debits once and settle or refund does not write twice" do
    record(5_000, "inflow")
    document_id = SecureRandom.uuid
    first = @ledger.debit(customer_id: @customer.id, document_id: document_id, amount_cents: 2_000, currency: "EUR", idempotency_key: "once")
    second = @ledger.debit(customer_id: @customer.id, document_id: document_id, amount_cents: 2_000, currency: "EUR", idempotency_key: "once")

    assert_equal first[:payment_id], second[:payment_id]
    assert_equal 3_000, @ledger.balance(customer_id: @customer.id)[:amount_cents]
    assert_equal "refused", @ledger.debit(customer_id: @customer.id, document_id: document_id, amount_cents: 100, currency: "EUR", idempotency_key: "other")[:status]

    settled = @ledger.settle(payment_id: first[:payment_id])
    again = @ledger.settle(payment_id: first[:payment_id])
    assert_equal settled[:transaction_id], again[:transaction_id]
    assert_equal 1, Ledger::Transaction.where(document_id: document_id).count
    assert_equal 3_000, @ledger.balance(customer_id: @customer.id)[:amount_cents]

    other = @ledger.debit(customer_id: @customer.id, document_id: SecureRandom.uuid, amount_cents: 1_000, currency: "EUR", idempotency_key: "refund-me")
    assert_equal "refunded", @ledger.refund(payment_id: other[:payment_id])[:status]
    assert_equal "refunded", @ledger.refund(payment_id: other[:payment_id])[:status]
    assert_equal 3_000, @ledger.balance(customer_id: @customer.id)[:amount_cents]
    assert_equal @ledger.balance(customer_id: @customer.id)[:amount_cents], Ledger::Entry.joins(:wallet).sum(:amount_cents)
  end

  private
    def record(amount_cents, direction)
      if direction == "outflow"
        @ledger.record_transaction(customer_id: @customer.id, amount_cents: amount_cents, currency: "EUR", direction: "inflow", occurred_on: @date - 30)
      end
      @ledger.record_transaction(customer_id: @customer.id, amount_cents: amount_cents, currency: "EUR", direction: direction, occurred_on: @date)[:transaction_id]
    end
end
