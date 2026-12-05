module Qa
  FREELANCER_NAME = "Ada Lovelace"
  PASSWORD = "password"
  CURRENCY = "EUR"

  # One PDF set is addressed to FREELANCER_NAME, so every account uses that name.
  # The email is what separates the wallets. Each account can test every file.
  MEMBERS = %w[ada@localhost.test qa.one@localhost.test qa.two@localhost.test qa.three@localhost.test].freeze

  # Record inflows before the outflows they fund. Copies is 2 only where two
  # movements should fit one invoice and leave the choice to the customer.
  MOVEMENTS = [
    { amount_cents: 200_000, direction: "inflow", occurred_on: Date.new(2026, 3, 1), copies: 1 },
    { amount_cents: 15_000, direction: "outflow", occurred_on: Date.new(2026, 4, 2), copies: 1 },
    { amount_cents: 8_950, direction: "outflow", occurred_on: Date.new(2026, 4, 4), copies: 1 },
    { amount_cents: 32_000, direction: "inflow", occurred_on: Date.new(2026, 4, 5), copies: 1 },
    { amount_cents: 124_000, direction: "outflow", occurred_on: Date.new(2026, 4, 7), copies: 1 },
    { amount_cents: 6_000, direction: "outflow", occurred_on: Date.new(2026, 4, 7), copies: 1 },
    { amount_cents: 50_000, direction: "inflow", occurred_on: Date.new(2026, 4, 9), copies: 1 },
    { amount_cents: 4_200, direction: "outflow", occurred_on: Date.new(2026, 4, 10), copies: 2 },
    { amount_cents: 20_000, direction: "inflow", occurred_on: Date.new(2026, 4, 11), copies: 1 },
    { amount_cents: 18_000, direction: "inflow", occurred_on: Date.new(2026, 4, 12), copies: 2 }
  ].freeze

  INVOICES = [
    { file: "01-paper-co.pdf", role: :supplier, counterparty: "Paper Co", date: Date.new(2026, 4, 2), amount_cents: 15_000, currency: "EUR", path: :matched },
    { file: "02-northwind-tools.pdf", role: :supplier, counterparty: "Northwind Tools", date: Date.new(2026, 4, 3), amount_cents: 24_000, currency: "EUR", path: :payable },
    { file: "03-harbor-studio.pdf", role: :supplier, counterparty: "Harbor Studio", date: Date.new(2026, 4, 4), amount_cents: 8_950, currency: "EUR", path: :matched },
    { file: "04-northwind.pdf", role: :client, counterparty: "Northwind", date: Date.new(2026, 4, 5), amount_cents: 32_000, currency: "EUR", path: :matched },
    { file: "05-bright-and-co.pdf", role: :client, counterparty: "Bright & Co", date: Date.new(2026, 4, 6), amount_cents: 7_500, currency: "EUR", path: :unmatched },
    { file: "06-field-goods.pdf", role: :supplier, counterparty: "Field Goods", date: Date.new(2026, 4, 7), amount_cents: 124_000, currency: "EUR", path: :matched },
    { file: "07-metro-print.pdf", role: :supplier, counterparty: "Metro Print", date: Date.new(2026, 4, 8), amount_cents: 6_000, currency: "EUR", path: :payable },
    { file: "08-oak-lane.pdf", role: :client, counterparty: "Oak Lane", date: Date.new(2026, 4, 9), amount_cents: 50_000, currency: "EUR", path: :matched },
    { file: "09-cedar-labs.pdf", role: :supplier, counterparty: "Cedar Labs", date: Date.new(2026, 4, 10), amount_cents: 4_200, currency: "EUR", path: :supplier_choice },
    { file: "10-westmill.pdf", role: :client, counterparty: "Westmill", date: Date.new(2026, 4, 11), amount_cents: 21_000, currency: "EUR", path: :unmatched },
    { file: "11-studio-notes.pdf", role: :notes, path: :needs_kind },
    { file: "12-foreign-supply.pdf", role: :supplier, counterparty: "Foreign Supply", date: Date.new(2026, 4, 14), amount_cents: 10_000, currency: "USD", path: :needs_kind },
    { file: "13-west-dock.pdf", role: :client, counterparty: "West Dock", date: Date.new(2026, 4, 12), amount_cents: 18_000, currency: "EUR", path: :client_choice },
    { file: "14-granite-works.pdf", role: :supplier, counterparty: "Granite Works", date: Date.new(2026, 4, 13), amount_cents: 900_000, currency: "EUR", path: :payable_short }
  ].freeze

  SENTENCES = {
    identifying: "Reading the invoice.",
    needs_kind: "This file needs a kind, an amount, and a date.",
    matched: "Matched to a transaction.",
    payable: "No transaction matched. You can pay this supplier invoice.",
    unmatched: "No transaction matched this client invoice.",
    paying: "Payment is in progress.",
    closed: "Closed. This file is not an invoice.",
    wallet_short: "The wallet does not cover this invoice. Nothing was paid."
  }.freeze

  def self.invoice(file)
    INVOICES.find { |candidate| candidate[:file] == file } || raise("Unknown QA invoice #{file}")
  end

  def self.wallet_cents
    MOVEMENTS.sum do |movement|
      signed = movement[:direction] == "inflow" ? movement[:amount_cents] : -movement[:amount_cents]
      signed * movement[:copies]
    end
  end

  def self.amount_label(cents)
    major = cents.abs / 100
    minor = cents.abs % 100
    grouped = major.to_s.reverse.gsub(/(\d{3})(?=\d)/, "\\1,").reverse
    format("%s%s.%02d", cents.negative? ? "-" : "", grouped, minor)
  end

  def self.lines(invoice)
    return [ "Studio notes", "Bring the samples on Monday." ] if invoice[:role] == :notes

    from, bill = if invoice[:role] == :supplier
      [ invoice[:counterparty], FREELANCER_NAME ]
    else
      [ FREELANCER_NAME, invoice[:counterparty] ]
    end
    [
      "From: #{from}",
      "Bill to: #{bill}",
      "Date: #{invoice[:date].iso8601}",
      "Total: #{amount_label(invoice[:amount_cents])} #{invoice[:currency]}"
    ]
  end

  def self.pdf_bytes(invoice)
    InvoicePdf.build(lines(invoice))
  end

  def self.write_files!(directory)
    directory = Pathname(directory)
    directory.mkpath
    INVOICES.each { |invoice| directory.join(invoice[:file]).binwrite(pdf_bytes(invoice)) }
  end

  def self.prepare_member!(email)
    user = User.find_or_initialize_by(email_address: email)
    if user.new_record?
      user.password = PASSWORD
      user.password_confirmation = PASSWORD
      user.save!
    end

    customer = user.customer || user.create_customer!(name: FREELANCER_NAME)
    customer.update!(name: FREELANCER_NAME) if customer.name != FREELANCER_NAME
    record_wallet!(customer.id)
  end

  def self.record_wallet!(customer_id)
    ledger = Ledger::Client.new
    ledger.open_wallet(customer_id: customer_id)
    wallet_id = Ledger::Wallet.find_by!(customer_id: customer_id).id

    MOVEMENTS.each do |movement|
      existing = Ledger::Transaction.where(
        wallet_id: wallet_id,
        amount_cents: movement[:amount_cents],
        currency: CURRENCY,
        direction: movement[:direction],
        occurred_on: movement[:occurred_on]
      ).count
      missing = movement[:copies] - existing
      next if missing <= 0

      missing.times do
        result = ledger.record_transaction(
          customer_id: customer_id,
          amount_cents: movement[:amount_cents],
          currency: CURRENCY,
          direction: movement[:direction],
          occurred_on: movement[:occurred_on]
        )
        raise "Could not record #{movement.inspect}: #{result.inspect}" unless result[:status] == "recorded"
      end
    end

    ledger.balance(customer_id: customer_id)
  end
end
