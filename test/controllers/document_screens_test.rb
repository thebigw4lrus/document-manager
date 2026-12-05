require "test_helper"

class DocumentScreensTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @customer = create_customer
    sign_in_as(@customer.user)
  end

  test "the interface declares one typeface and one accent" do
    css = Rails.root.join("app/assets/tailwind/application.css").read
    assert_includes css, 'font-family: "Figtree"'
    assert_equal 1, css.scan("--color-accent:").size
    assert_includes css, "@media (prefers-reduced-motion: no-preference)"
  end

  test "sign-up and sign-in each have one strong control" do
    sign_out
    get new_registration_path
    assert_response :success
    assert_select "h1", "Sign up"
    assert_select "input.action", count: 1
    assert_select "a[href='#{new_session_path}']", text: "Back"
    assert_select "a.action", text: "Back", count: 0

    get new_session_path
    assert_response :success
    assert_select "h1", "Sign in"
    assert_select "input.action", count: 1
    assert_select "a", text: "Back", count: 0
    assert_select "button.quiet", text: "Log off", count: 0

    get new_session_path, headers: { "HTTP_REFERER" => new_registration_url }
    assert_select "a[href='#{new_registration_path}']", text: "Back"
  end

  test "the invoice list states the wallet and the pipeline in words" do
    store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 124_000, currency: "EUR", invoice_date: Date.new(2026, 4, 2))

    get documents_path

    assert_response :success
    assert_select "#balance", "Wallet €0.00"
    assert_select "#documents", text: /No transaction matched\. You can pay this supplier invoice\./
    assert_select "#documents", text: /€1,240\.00/
    assert_select "#documents .tag", "To pay"
    assert_select "h1", "Invoices"
    assert_select "nav[aria-label=Sections] a[aria-current=page]", "Invoices"
    assert_select "nav[aria-label=Sections] a", "Transactions"
    assert_select "h1", text: "Transactions", count: 0
    assert_select "button", text: "Pay", count: 0
    assert_select "label.action[for=pdf]", "Upload invoice"
    assert_select "input#pdf[type=file]"
  end

  test "transactions name the invoice they matched" do
    document = store_document(@customer, status: "matched", kind: "supplier_invoice", amount_cents: 15_000, currency: "EUR", invoice_date: Date.new(2026, 4, 2))
    ledger = Ledger::Client.new
    ledger.record_transaction(customer_id: @customer.id, amount_cents: 15_000, currency: "EUR", direction: "inflow", occurred_on: Date.new(2026, 3, 1))
    outflow = ledger.record_transaction(customer_id: @customer.id, amount_cents: 15_000, currency: "EUR", direction: "outflow", occurred_on: Date.new(2026, 4, 2))
    assert_equal "linked", ledger.link(
      customer_id: @customer.id,
      document_id: document.id,
      transaction_id: outflow[:transaction_id],
      amount_cents: 15_000,
      currency: "EUR",
      direction: "outflow",
      invoice_date: Date.new(2026, 4, 2)
    )[:status]

    get transactions_path

    assert_response :success
    assert_select "h1", "Transactions"
    assert_select "nav[aria-label=Sections] a[aria-current=page]", "Transactions"
    assert_select "#transactions", text: /Matched to/
    assert_select "#transactions a", "invoice.pdf"
    assert_select "#transactions", text: /No invoice/
    assert_select "#transactions .tag", text: "Out"
    assert_select "#transactions .tag", text: "In"
  end

  test "each pipeline state is a sentence and pay is the only strong control when payable" do
    sentences = {
      "identifying" => "Reading the invoice.",
      "needs_kind" => "This file needs a kind, an amount, and a date.",
      "matching" => "Looking for a matching transaction.",
      "matched" => "Matched to a transaction.",
      "payable" => "No transaction matched. You can pay this supplier invoice.",
      "unmatched" => "No transaction matched this client invoice.",
      "paying" => "Payment is in progress.",
      "closed" => "Closed. This file is not an invoice."
    }
    strong = { "needs_kind" => 1, "payable" => 1 }

    sentences.each do |status, sentence|
      document = store_document(
        @customer,
        status: status,
        kind: (status == "needs_kind" ? nil : "supplier_invoice"),
        amount_cents: 124_000,
        currency: "EUR",
        invoice_date: Date.new(2026, 4, 2)
      )

      get document_path(document)

      assert_response :success
      assert_select "##{dom_id(document)} #pipeline_state", sentence
      assert_select "a[href='#{documents_path}']", text: "Back"
      assert_select "a[href='#{documents_path}']", text: "All invoices"
      assert_select "a.action", text: "Back", count: 0
      assert_select "#amount", "€1,240.00"
      assert_select "##{dom_id(document)} .action", count: strong.fetch(status, 0)
      assert_select "button", text: "Pay", count: (status == "payable" ? 1 : 0)
    end
  end

  test "back stays inside the app and remembers the list that opened the invoice" do
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 15_000, currency: "EUR", invoice_date: Date.new(2026, 4, 2))

    get document_path(document), headers: { "HTTP_REFERER" => "https://evil.example/transactions" }
    assert_select "a[href='#{documents_path}']", text: "Back"
    assert_select "a[href^='https://evil.example']", count: 0

    get document_path(document), headers: { "HTTP_REFERER" => transactions_url }
    assert_select "a[href='#{transactions_path}']", text: "Back"

    get document_path(document), headers: { "HTTP_REFERER" => pay_document_url(document) }
    assert_select "a[href='#{transactions_path}']", text: "Back"

    get document_path(document), headers: { "HTTP_REFERER" => documents_url }
    assert_select "a[href='#{documents_path}']", text: "Back"
  end

  test "a short wallet is stated in words and pay stays available" do
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 900_000, currency: "EUR", invoice_date: Date.new(2026, 4, 13))
    document.update!(wallet_short: true)

    get document_path(document)

    assert_select "#pipeline_state", "No transaction matched. You can pay this supplier invoice."
    assert_select "#payment_refusal", "The wallet does not cover this invoice. Nothing was paid."
    assert_select "turbo-cable-stream-source[channel='DocumentUpdatesChannel']"
    assert_select "button", text: "Pay", count: 1

    get documents_path
    assert_select "#documents", text: /The wallet does not cover this invoice\. Nothing was paid\./
  end
end
