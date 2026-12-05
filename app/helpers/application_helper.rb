module ApplicationHelper
  def format_cents(cents, currency)
    return "—" if cents.nil?

    Money.from_cents(cents, currency.presence || "EUR").format
  end

  def cents_to_amount(cents)
    return if cents.nil?

    format("%d.%02d", cents / 100, cents.abs % 100)
  end

  def wallet_short_sentence
    "The wallet does not cover this invoice. Nothing was paid."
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

  def state_label(status)
    {
      "received" => "Waiting",
      "identifying" => "Reading",
      "needs_kind" => "Needs a kind",
      "matching" => "Matching",
      "matched" => "Matched",
      "payable" => "To pay",
      "unmatched" => "Unmatched",
      "paying" => "Paying",
      "closed" => "Closed"
    }[status]
  end

  def state_tag(status)
    tag.span(state_label(status), class: state_tag_class(status))
  end

  def direction_label(direction)
    direction == "inflow" ? "In" : "Out"
  end

  def section_link_options(section)
    if section_current?(section)
      { class: "active font-semibold", aria: { current: "page" } }
    else
      { class: "" }
    end
  end

  private
    def section_current?(section)
      on_invoices = controller_name == "documents" && action_name != "transactions"
      section == (on_invoices ? :invoices : :transactions)
    end

    def state_tag_class(status)
      case status
      when "payable" then "badge badge-outline badge-primary tag"
      when "matched" then "badge badge-primary tag"
      when "identifying", "matching", "paying" then "badge badge-neutral tag"
      else "badge badge-ghost tag"
      end
    end
end
