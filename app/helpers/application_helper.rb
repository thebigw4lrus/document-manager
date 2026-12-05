module ApplicationHelper
  def format_cents(cents, currency)
    return "—" if cents.nil?

    Money.from_cents(cents, currency.presence || "EUR").format
  end

  def cents_to_amount(cents)
    return if cents.nil?

    format("%d.%02d", cents / 100, cents.abs % 100)
  end

  def pipeline_sentence(document)
    case document.status
    when "received" then "The invoice is waiting to be read."
    when "identifying" then "Reading the invoice."
    when "needs_kind" then "This file needs a kind, an amount, and a date."
    when "matching" then "Looking for a matching transaction."
    when "matched" then "Matched to a transaction."
    when "payable" then "No transaction matched. You can pay this supplier invoice."
    when "unmatched" then "No transaction matched this client invoice."
    when "paying" then "Payment is in progress."
    when "closed" then "Closed. This file is not an invoice."
    end
  end

  def kind_label(kind)
    case kind
    when "supplier_invoice" then "Supplier invoice"
    when "client_invoice" then "Client invoice"
    end
  end
end
