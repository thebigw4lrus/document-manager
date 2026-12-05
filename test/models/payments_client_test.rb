require "test_helper"

class PaymentsClientTest < ActiveSupport::TestCase
  test "the same payment and attempt returns the original result" do
    Payments::Client.scripted_outcomes = %w[succeeded failed]
    client = Payments::Client.new
    payment_id = SecureRandom.uuid

    assert_equal "succeeded", client.send(payment_id: payment_id, attempt: 1, amount_cents: 100, currency: "EUR")
    assert_equal "succeeded", client.send(payment_id: payment_id, attempt: 1, amount_cents: 100, currency: "EUR")
    assert_equal "failed", client.send(payment_id: payment_id, attempt: 2, amount_cents: 100, currency: "EUR")
    assert_equal 2, Payments::Attempt.where(payment_id: payment_id).count
  end

  test "a failed send writes nothing in the ledger" do
    customer = create_customer
    ledger = Ledger::Client.new
    ledger.record_transaction(customer_id: customer.id, amount_cents: 500, currency: "EUR", direction: "inflow", occurred_on: Date.current)
    debited = ledger.debit(customer_id: customer.id, document_id: SecureRandom.uuid, amount_cents: 200, currency: "EUR", idempotency_key: "send")
    Payments::Client.scripted_outcomes = %w[failed]

    assert_equal "failed", Payments::Client.new.send(payment_id: debited[:payment_id], attempt: 1, amount_cents: 200, currency: "EUR")
    assert_equal "debited", Ledger::Payment.find(debited[:payment_id]).status
    assert_equal 300, ledger.balance(customer_id: customer.id)[:amount_cents]
  end
end
