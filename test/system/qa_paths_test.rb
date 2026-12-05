require "application_system_test_case"

class QaPathsTest < ApplicationSystemTestCase
  setup { @dir = Dir.mktmpdir("qa-paths") }
  teardown { FileUtils.remove_entry(@dir) if @dir }

  test "a mismatched password stays on sign up" do
    visit new_registration_path
    fill_in "Email", with: "qa-mismatch-#{SecureRandom.hex(4)}@example.com"
    fill_in "Your name", with: Qa::FREELANCER_NAME
    fill_in "Password", with: Qa::PASSWORD
    fill_in "Confirm password", with: "different"
    click_button "Create account"

    assert_text "doesn't match"
    assert_no_text "No invoices yet."
  end

  test "a password reset replaces the password" do
    sign_up
    click_button "Log off"

    click_link "Forgot password?"
    fill_in "Email", with: @email
    click_button "Email reset instructions"
    assert_text "Password reset instructions sent (if user with that email address exists)."

    visit edit_password_path("not-a-token")
    assert_text "Password reset link is invalid or has expired."

    visit edit_password_path(User.find_by!(email_address: @email).password_reset_token)
    fill_in "New password", with: "new-password"
    fill_in "Confirm password", with: "different"
    click_button "Save"
    assert_text "Passwords did not match."

    fill_in "New password", with: "new-password"
    fill_in "Confirm password", with: "new-password"
    click_button "Save"
    assert_text "Password has been reset."

    fill_in "Email", with: @email
    fill_in "Password", with: Qa::PASSWORD
    click_button "Sign in"
    assert_text "Try another email address or password."

    fill_in "Email", with: @email
    fill_in "Password", with: "new-password"
    click_button "Sign in"
    assert_text "No invoices yet."
    assert_text wallet_label
  end

  test "the wallet is funded before any invoice is uploaded" do
    sign_up
    visit documents_path
    assert_text "No invoices yet."
    assert_text wallet_label
  end

  test "one matching supplier transaction is linked and pay is absent" do
    sign_up
    upload "01-paper-co.pdf"
    assert_sentence :matched
    assert_text "€150.00"
    assert_text "Supplier invoice"
    assert_text "2 April 2026"
    assert_selector "a[href$='/file']", text: "Open PDF"
    assert_no_button "Pay"
    assert_wallet
    assert_text "01-paper-co.pdf"
    assert_sentence :matched
  end

  test "a supplier invoice with cents matches" do
    sign_up
    upload "03-harbor-studio.pdf"
    assert_sentence :matched
    assert_text "€89.50"
    assert_no_button "Pay"
  end

  test "a supplier invoice with a thousands separator matches" do
    sign_up
    upload "06-field-goods.pdf"
    assert_sentence :matched
    assert_text "€1,240.00"
    assert_no_button "Pay"
  end

  test "one matching client transaction is linked and pay is absent" do
    sign_up
    upload "04-northwind.pdf"
    assert_sentence :matched
    assert_text "€320.00"
    assert_text "Client invoice"
    assert_no_button "Pay"
  end

  test "another matching client inflow is linked" do
    sign_up
    upload "08-oak-lane.pdf"
    assert_sentence :matched
    assert_text "€500.00"
    assert_text "Client invoice"
    assert_no_button "Pay"
  end

  test "a client invoice with no transaction stays unmatched" do
    sign_up
    upload "05-bright-and-co.pdf"
    assert_sentence :unmatched
    assert_text "€75.00"
    assert_no_button "Pay"
    assert_no_selector "#candidates"
  end

  test "a client invoice does not match a different amount on the same day" do
    sign_up
    upload "10-westmill.pdf"
    assert_sentence :unmatched
    assert_text "€210.00"
    assert_no_button "Pay"
    assert_no_selector "#candidates"
  end

  test "a supplier invoice dated beside a same amount stays payable" do
    sign_up
    upload "07-metro-print.pdf"
    assert_sentence :payable
    assert_text "€60.00"
    assert_button "Pay"
    assert_no_selector "#candidates"
    assert_wallet
  end

  test "two supplier transactions can be linked" do
    sign_up
    upload "09-cedar-labs.pdf"
    assert_sentence :payable
    assert_button "Pay"
    assert_selector "#candidates tr", count: 2

    within(first("#candidates tr")) { click_button "Link this transaction" }
    assert_sentence :matched
    assert_no_button "Pay"
    assert_no_selector "#candidates"
  end

  test "two client transactions can be linked and pay is absent" do
    sign_up
    upload "13-west-dock.pdf"
    assert_sentence :unmatched
    assert_no_button "Pay"
    assert_selector "#candidates tr", count: 2

    within(first("#candidates tr")) { click_button "Link this transaction" }
    assert_sentence :matched
    assert_no_button "Pay"
  end

  test "an unreadable file asks for a kind and then matches" do
    sign_up
    upload "11-studio-notes.pdf"
    assert_sentence :needs_kind
    assert_button "Use this kind"
    assert_button "This is not an invoice"
    assert_no_button "Pay"

    choose_kind label: "Supplier invoice", amount: "150.00", date: "2026-04-02", button: "Use this kind"
    assert_sentence :matched
    assert_text "€150.00"
    assert_text "2 April 2026"
    assert_no_button "Pay"
  end

  test "an unreadable file can be closed" do
    sign_up
    upload "11-studio-notes.pdf"
    assert_sentence :needs_kind
    click_button "This is not an invoice"
    assert_sentence :closed
    assert_no_button "Use this kind"
    assert_no_button "Pay"
    assert_no_selector "summary", text: "Correct the kind"
  end

  test "a foreign currency invoice asks for a kind in the wallet currency" do
    sign_up
    upload "12-foreign-supply.pdf"
    assert_sentence :needs_kind
    assert_no_text "USD"

    choose_kind label: "Supplier invoice", amount: "100.00", date: "2026-04-14", button: "Use this kind"
    assert_sentence :payable
    assert_text "€100.00"
    assert_text "14 April 2026"
    assert_button "Pay"
  end

  test "correcting a matched invoice can make it payable" do
    sign_up
    upload "01-paper-co.pdf"
    assert_sentence :matched

    choose_kind label: "Client invoice", amount: "75.00", date: "2026-04-06", button: "Correct the kind"
    assert_sentence :unmatched
    assert_text "€75.00"
    assert_text "Client invoice"
    assert_text "6 April 2026"
    assert_no_button "Pay"
  end

  test "paying a supplier invoice settles it and lowers the wallet" do
    sign_up
    Payments::Client.scripted_outcomes = %w[succeeded]
    upload "02-northwind-tools.pdf"
    assert_sentence :payable
    assert_selector "summary", text: "Correct the kind"

    pay
    assert_sentence :matched
    assert_no_button "Pay"
    assert_no_selector "summary", text: "Correct the kind"
    assert_wallet(Qa.wallet_cents - 24_000)
  end

  test "three failed sends return the supplier invoice to payable" do
    sign_up
    Payments::Client.scripted_outcomes = %w[failed failed failed]
    upload "02-northwind-tools.pdf"
    assert_sentence :payable

    pay
    assert_sentence :payable
    assert_no_text Qa::SENTENCES.fetch(:wallet_short)
    assert_button "Pay"
    assert_selector "summary", text: "Correct the kind"
    assert_wallet
  end

  test "a short payment replaces the open invoice when the result arrives first" do
    sign_up
    upload "14-granite-works.pdf"
    assert_sentence :payable

    click_button "Pay"
    assert_sentence :paying
    perform_enqueued_jobs

    assert_text Qa::SENTENCES.fetch(:wallet_short)
    assert_sentence :payable
    assert_button "Pay"
  end

  test "paying more than the wallet holds leaves the invoice payable" do
    sign_up
    upload "14-granite-works.pdf"
    assert_sentence :payable
    assert_text "€9,000.00"
    assert_button "Pay"

    pay
    assert_sentence :payable
    assert_text Qa::SENTENCES.fetch(:wallet_short)
    assert_button "Pay"
    assert_text "€9,000.00"
    assert_wallet
  end

  test "back returns to the list that opened the invoice" do
    sign_up
    upload "01-paper-co.pdf"
    assert_sentence :matched

    visit transactions_path
    click_link "01-paper-co.pdf"
    assert_sentence :matched
    click_link "Back"
    assert_selector "h1", text: "Transactions"

    click_link "01-paper-co.pdf"
    click_link "All invoices"
    assert_selector "h1", text: "Invoices"

    click_link "01-paper-co.pdf"
    click_link "Back"
    assert_selector "h1", text: "Invoices"
  end

  test "back leaves sign up for sign in" do
    visit new_registration_path
    click_link "Back"
    assert_selector "h1", text: "Sign in"
  end

  private
    def sign_up
      @email = "qa-#{SecureRandom.hex(4)}@example.com"
      visit new_registration_path
      fill_in "Email", with: @email
      fill_in "Your name", with: Qa::FREELANCER_NAME
      fill_in "Password", with: Qa::PASSWORD
      fill_in "Confirm password", with: Qa::PASSWORD
      click_button "Create account"
      assert_text "No invoices yet."
      Qa.record_wallet!(User.find_by!(email_address: @email).customer.id)
    end

    def upload(file)
      invoice = Qa.invoice(file)
      path = File.join(@dir, invoice[:file])
      File.binwrite(path, Qa.pdf_bytes(invoice))
      attach_file "Upload invoice", path
      assert_sentence :identifying
      wait_for_stream
      perform_enqueued_jobs
    end

    def pay
      click_button "Pay"
      assert_sentence :paying
      assert_no_button "Pay"
      wait_for_stream
      perform_enqueued_jobs
    end

    def choose_kind(label:, amount:, date:, button:)
      if button == "Correct the kind"
        find("summary", text: "Correct the kind").click
        button = "Save this kind"
      end
      select label, from: "Kind"
      fill_in "Amount", with: amount
      execute_script("arguments[0].value = arguments[1]", find_field("Invoice date"), date)
      click_button button
    end

    def assert_sentence(key)
      assert_text Qa::SENTENCES.fetch(key)
    end

    def assert_wallet(cents = Qa.wallet_cents)
      click_link "All invoices"
      assert_text wallet_label(cents)
    end

    def wallet_label(cents = Qa.wallet_cents)
      "Wallet #{Money.from_cents(cents, Qa::CURRENCY).format}"
    end
end
