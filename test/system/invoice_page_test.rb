require "application_system_test_case"

class InvoicePageTest < ApplicationSystemTestCase
  test "identification and payment replace the invoice in place" do
    email = "ada-#{SecureRandom.hex(4)}@example.com"
    visit new_registration_path
    fill_in "Email", with: email
    fill_in "Your name", with: "Ada Lovelace"
    fill_in "Password", with: "password"
    fill_in "Confirm password", with: "password"
    click_button "Create account"
    assert_text "No invoices yet."

    customer = User.find_by!(email_address: email).customer
    Ledger::Client.new.record_transaction(customer_id: customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    Payments::Client.scripted_outcomes = %w[succeeded]

    attach_file "Invoice PDF", supplier_pdf
    click_button "Upload invoice"
    assert_text "Reading the invoice."
    wait_for_stream
    perform_enqueued_jobs
    assert_text "No transaction matched. You can pay this supplier invoice."
    assert_button "Pay"

    click_button "Pay"
    assert_text "Payment is in progress."
    assert_no_button "Pay"
    wait_for_stream
    perform_enqueued_jobs
    assert_text "Matched to a transaction."
    assert_no_button "Pay"
  end

  private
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
