require "test_helper"
require "turbo/broadcastable/test_helper"

class PageUpdateTest < ActiveSupport::TestCase
  include ActionView::RecordIdentifier
  include Turbo::Broadcastable::TestHelper

  setup { @customer = create_customer(name: "Ada Lovelace") }

  test "identification replaces the invoice with the payable sentence" do
    result = Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf(body: supplier_pdf))
    document = result[:document]

    payloads = capture_turbo_stream_broadcasts(document) { perform_enqueued_jobs }
    html = payloads.first.to_html

    assert document.reload.payable?
    assert_equal 1, payloads.size
    assert_includes html, %(target="#{dom_id(document)}")
    assert_includes html, "No transaction matched. You can pay this supplier invoice."
    assert_includes html, ">Pay<"
  end

  test "a refused debit replaces paying with the wallet sentence and keeps pay" do
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 900_000, currency: "EUR", invoice_date: Date.new(2026, 4, 13))
    Documents::Pipeline.new.pay(document, idempotency_key: "short-page")

    payloads = capture_turbo_stream_broadcasts(document) { perform_enqueued_jobs }
    html = payloads.first.to_html

    assert document.reload.wallet_short?
    assert document.payable?
    assert_includes html, "The wallet does not cover this invoice. Nothing was paid."
    assert_includes html, "No transaction matched. You can pay this supplier invoice."
    assert_includes html, ">Pay<"
  end

  test "a finished payment replaces paying with matched and removes pay" do
    Ledger::Client.new.record_transaction(customer_id: @customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    Payments::Client.scripted_outcomes = %w[succeeded]
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 15_000, currency: "EUR", invoice_date: Date.new(2026, 4, 2))
    Documents::Pipeline.new.pay(document, idempotency_key: "pay-page")

    payloads = capture_turbo_stream_broadcasts(document) { perform_enqueued_jobs }
    html = payloads.first.to_html

    assert document.reload.matched?
    assert_includes html, "Matched to a transaction."
    assert_not_includes html, ">Pay<"
  end

  private
    def supplier_pdf
      InvoicePdf.build([
        "From: Paper Co",
        "Bill to: Ada Lovelace",
        "Date: 2026-04-02",
        "Total: 150.00 EUR"
      ])
    end
end
