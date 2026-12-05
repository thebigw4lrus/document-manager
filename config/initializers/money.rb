Money.default_currency = Money::Currency.new("EUR")
Money.rounding_mode = BigDecimal::ROUND_HALF_EVEN
Money.locale_backend = nil
Money.default_formatting_rules = { thousands_separator: ",", decimal_mark: "." }
