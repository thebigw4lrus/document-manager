require "test_helper"

class IntakeAndIdentificationTest < ActiveSupport::TestCase
  setup { @customer = create_customer(name: "Ada Lovelace") }

  test "a supplier invoice with no transaction becomes payable" do
    result = upload(supplier_lines)
    perform_enqueued_jobs
    document = result[:document].reload

    assert document.payable?
    assert_equal 15_000, document.amount_cents
    assert_equal "EUR", document.currency
    assert_equal Date.new(2026, 4, 2), document.invoice_date
  end

  test "a client invoice with no transaction stays unmatched" do
    result = upload([
      "From: Ada Lovelace",
      "Bill to: Northwind",
      "Date: 2026-04-02",
      "Total: 80.00 EUR"
    ])
    perform_enqueued_jobs

    assert result[:document].reload.unmatched?
  end

  test "one fitting transaction is matched without asking" do
    Ledger::Client.new.record_transaction(customer_id: @customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    Ledger::Client.new.record_transaction(customer_id: @customer.id, amount_cents: 15_000, currency: "EUR", direction: "outflow", occurred_on: Date.new(2026, 4, 2))
    result = upload(supplier_lines)
    perform_enqueued_jobs

    assert result[:document].reload.matched?
    assert result[:document].match_transaction_id
  end

  test "an unreadable file asks for a kind and still spends the allowance" do
    result = Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf(body: "%PDF-1.4\n"))
    perform_enqueued_jobs

    assert result[:document].reload.needs_kind?
    assert_equal 1, Documents::Allowance.find_by!(customer_id: @customer.id).request_count
  end

  test "the eleventh submit is refused and does not store a document" do
    10.times { Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf(body: "%PDF-1.4\n")) }
    assert_no_difference -> { Documents::Document.count } do
      result = Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf)
      assert_equal "limited", result[:status]
      assert result[:reset_at]
    end
    assert_equal 10, Documents::Allowance.find_by!(customer_id: @customer.id).request_count
  end

  test "a full identification queue stores nothing and does not spend the allowance" do
    previous = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    Documents.identification_queue_max.times { IdentifyDocumentJob.perform_later(SecureRandom.uuid) }

    assert_no_difference [ -> { Documents::Document.count }, -> { Documents::Allowance.count } ] do
      result = Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf)
      assert_equal "busy", result[:status]
    end
  ensure
    ActiveJob::Base.queue_adapter = previous
  end

  private
    def upload(lines)
      Documents::Pipeline.new.submit(customer: @customer, upload: uploaded_pdf(body: InvoicePdf.build(lines)))
    end

    def supplier_lines
      [ "From: Paper Co", "Bill to: Ada Lovelace", "Date: 2026-04-02", "Total: 150.00 EUR" ]
    end
end
