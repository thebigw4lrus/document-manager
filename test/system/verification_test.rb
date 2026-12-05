require "application_system_test_case"

class VerificationTest < ApplicationSystemTestCase
  test "sign up, log off, and log in" do
    sign_up
    click_button "Log off"
    assert_text "Sign in"

    visit documents_path
    assert_text "Sign in"
    fill_in "Email", with: @email
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_text "No invoices yet."
  end

  test "a matched invoice stays matched and does not offer pay" do
    sign_up
    Ledger::Client.new.record_transaction(customer_id: customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    Ledger::Client.new.record_transaction(customer_id: customer.id, amount_cents: 15_000, currency: "EUR", direction: "outflow", occurred_on: Date.new(2026, 4, 2))

    upload_supplier_invoice
    assert_text "Reading the invoice."
    wait_for_stream
    perform_enqueued_jobs

    assert_text "Matched to a transaction."
    assert_no_button "Pay"
  end

  test "paying an unmatched supplier invoice shows paying and then the result" do
    sign_up
    Ledger::Client.new.record_transaction(customer_id: customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    Payments::Client.scripted_outcomes = %w[succeeded]

    upload_supplier_invoice
    assert_text "Reading the invoice."
    wait_for_stream
    perform_enqueued_jobs
    assert_text "No transaction matched. You can pay this supplier invoice."

    click_button "Pay"
    assert_text "Payment is in progress."
    assert_no_button "Pay"
    wait_for_stream
    perform_enqueued_jobs

    assert_text "Matched to a transaction."
    assert_no_button "Pay"
  end

  test "every failed send returns the invoice to payable" do
    sign_up
    Ledger::Client.new.record_transaction(customer_id: customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    Payments::Client.scripted_outcomes = %w[failed failed failed]

    upload_supplier_invoice
    assert_text "Reading the invoice."
    wait_for_stream
    perform_enqueued_jobs
    click_button "Pay"
    assert_text "Payment is in progress."
    wait_for_stream
    perform_enqueued_jobs

    assert_text "No transaction matched. You can pay this supplier invoice."
    assert_button "Pay"
    click_link "All invoices"
    assert_text "Wallet €150.00"
  end

  test "a further upload is refused when the hourly allowance is full" do
    sign_up
    10.times { Documents::Pipeline.new.submit(customer: customer, upload: uploaded_pdf(body: "%PDF-1.4\n")) }
    clear_enqueued_jobs

    visit documents_path
    attach_file "Invoice PDF", supplier_pdf
    click_button "Upload invoice"

    assert_text "The hourly upload allowance is used until"
    assert_equal 10, Documents::Document.where(customer_id: customer.id).count
  end

  test "a further upload is refused when the identification queue is full" do
    sign_up
    previous = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    Documents.identification_queue_max.times { IdentifyDocumentJob.perform_later(SecureRandom.uuid) }
    ActiveJob::Base.queue_adapter = previous

    visit documents_path
    attach_file "Invoice PDF", supplier_pdf
    click_button "Upload invoice"

    assert_text "Intake is busy. Nothing was stored."
    assert_equal 0, Documents::Document.where(customer_id: customer.id).count
  ensure
    ActiveJob::Base.queue_adapter = previous if previous
    SolidQueue::ReadyExecution.delete_all
    SolidQueue::Job.delete_all
  end

  private
    def sign_up
      @email = "vale-#{SecureRandom.hex(4)}@example.com"
      visit new_registration_path
      fill_in "Email", with: @email
      fill_in "Your name", with: "Ada Lovelace"
      fill_in "Password", with: "password"
      fill_in "Confirm password", with: "password"
      click_button "Create account"
      assert_text "No invoices yet."
    end

    def customer
      User.find_by!(email_address: @email).customer
    end

    def upload_supplier_invoice
      attach_file "Invoice PDF", supplier_pdf
      click_button "Upload invoice"
    end

    def supplier_pdf
      @supplier_pdf = Tempfile.new([ "invoice", ".pdf" ])
      @supplier_pdf.binmode
      @supplier_pdf.write(InvoicePdf.build([
        "From: Paper Co",
        "Bill to: Ada Lovelace",
        "Date: 2026-04-02",
        "Total: 150.00 EUR"
      ]))
      @supplier_pdf.close
      @supplier_pdf.path
    end
end
