require "pdf/reader"

module Identification
  class Extractor
    def extract(path, freelancer_name:)
      text = PDF::Reader.new(path).pages.map(&:text).join("\n")
      read(text, freelancer_name)
    rescue StandardError
      uncertain
    end

    private
      def read(text, freelancer_name)
        amount_cents, currency = amount_and_currency(text)
        date = text[/Date:\s*(\d{4}-\d{2}-\d{2})/, 1]
        kind = kind_for(text, freelancer_name)
        return uncertain if kind == "uncertain" || amount_cents.nil? || currency.blank? || date.blank?

        { kind: kind, amount_cents: amount_cents, currency: currency, invoice_date: Date.iso8601(date), excerpt: text.squish.truncate(500) }
      rescue Date::Error
        uncertain
      end

      def kind_for(text, freelancer_name)
        name = freelancer_name.to_s.strip.downcase
        billed = field(text, "Bill to")&.downcase == name
        issued = field(text, "From")&.downcase == name
        return "uncertain" if billed == issued

        billed ? "supplier_invoice" : "client_invoice"
      end

      def field(text, label)
        text[/#{Regexp.escape(label)}:\s*(.+)/i, 1]&.strip
      end

      def amount_and_currency(text)
        if (match = text.match(/Total:\s*([0-9][0-9,]*(?:\.[0-9]{2})?)\s+([A-Z]{3})/))
          [ cents(match[1]), match[2] ]
        elsif (match = text.match(/Total:\s*([A-Z]{3})\s+([0-9][0-9,]*(?:\.[0-9]{2})?)/))
          [ cents(match[2]), match[1] ]
        end
      end

      def cents(raw)
        (BigDecimal(raw.delete(",")) * 100).round.to_i
      end

      def uncertain
        { kind: "uncertain", amount_cents: nil, currency: nil, invoice_date: nil, excerpt: nil }
      end
  end
end
