module ApplicationHelper
  def format_cents(cents, currency)
    return "—" if cents.nil?

    Money.from_cents(cents, currency.presence || "EUR").format
  end

  def cents_to_amount(cents)
    return if cents.nil?

    format("%d.%02d", cents / 100, cents.abs % 100)
  end
end
