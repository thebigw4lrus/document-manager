require "test_helper"

class PipelineTest < ActiveSupport::TestCase
  setup { @customer = create_customer }

  test "an upload is identified and stops when the kind is uncertain" do
    result = Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf)
    assert_equal "identifying", result[:status]
    assert_enqueued_with(job: IdentifyDocumentJob, args: [ result[:document].id ], queue: "identification")

    perform_enqueued_jobs
    assert result[:document].reload.needs_kind?
  end

  test "a chosen supplier kind with no transaction becomes payable" do
    document = store_document(@customer)
    result = Documents::Pipeline.new.resolve_kind(document, kind: "supplier_invoice", amount_cents: 12_400, currency: "EUR", invoice_date: Date.new(2026, 4, 2))

    assert_equal "payable", result[:status]
    assert document.reload.payable?
    assert_equal "outflow", document.direction
  end

  test "a chosen client kind with no transaction stays unmatched" do
    document = store_document(@customer)
    Documents::Pipeline.new.resolve_kind(document, kind: "client_invoice", amount_cents: 12_400, currency: "EUR", invoice_date: Date.new(2026, 4, 2))

    assert document.reload.unmatched?
    assert_equal "inflow", document.direction
  end

  test "pay accepts and three failed sends return the invoice to payable" do
    Ledger::Client.new.record_transaction(customer_id: @customer.id, amount_cents: 12_400, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 1, 1))
    Payments::Client.scripted_outcomes = %w[failed failed failed]
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 12_400, currency: "EUR", invoice_date: Date.new(2026, 4, 2))
    result = Documents::Pipeline.new.pay(document, idempotency_key: "pay-1")

    assert_equal "paying", result[:status]
    assert document.reload.paying?
    assert_enqueued_with(job: PaymentSequenceJob, args: [ document.id ], queue: "payments")

    Documents::Pipeline.new.pay(document, idempotency_key: "pay-1")
    assert_equal 1, enqueued_jobs.count { |job| job[:job] == PaymentSequenceJob }

    perform_enqueued_jobs
    assert document.reload.payable?
    assert_not document.wallet_short?
    assert_nil document.payment_id
  end

  test "a debit the wallet cannot cover stays payable and says nothing was paid" do
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 900_000, currency: "EUR", invoice_date: Date.new(2026, 4, 13))
    result = Documents::Pipeline.new.pay(document, idempotency_key: "short-1")

    assert_equal "paying", result[:status]
    perform_enqueued_jobs

    document.reload
    assert document.payable?
    assert document.wallet_short?
    assert_nil document.payment_id
    assert_nil document.idempotency_key
    assert_equal 0, Ledger::Client.new.balance(customer_id: @customer.id)[:amount_cents]

    Documents::Pipeline.new.resolve_kind(document, kind: "supplier_invoice", amount_cents: 100, currency: "EUR", invoice_date: Date.new(2026, 4, 2))
    assert document.reload.payable?
    assert_not document.wallet_short?
  end

  test "kind correction is refused while paying" do
    document = store_document(@customer, status: "paying", kind: "supplier_invoice", amount_cents: 100, currency: "EUR", invoice_date: Date.new(2026, 4, 2), idempotency_key: "pay-1")
    result = Documents::Pipeline.new.resolve_kind(document, kind: "client_invoice", amount_cents: 100, currency: "EUR", invoice_date: Date.new(2026, 4, 2))

    assert_equal "rejected", result[:status]
    assert document.reload.paying?
  end

  test "a file that is not an invoice can be closed" do
    document = store_document(@customer)
    assert_equal "closed", Documents::Pipeline.new.close(document)[:status]
    assert document.reload.closed?
  end

  test "money is formatted from integer cents" do
    assert_equal "€1,240.00", Money.from_cents(124_000, "EUR").format
  end
end
