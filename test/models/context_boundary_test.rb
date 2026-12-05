require "test_helper"

class ContextBoundaryTest < ActiveSupport::TestCase
  FORBIDDEN = {
    "app/contexts/documents" => /Ledger::(?!Client\b)|Payments::(?!Client\b)|Identification::(?!Client\b)/,
    "app/contexts/ledger" => /Documents::|Payments::|Identification::/,
    "app/contexts/payments" => /Documents::|Ledger::|Identification::/,
    "app/contexts/identification" => /Documents::|Ledger::|Payments::/,
    "app/jobs" => /Ledger::(?!Client\b)|Payments::(?!Client\b)|Identification::(?!Client\b)/,
    "app/controllers" => /Ledger::(?!Client\b)|Payments::(?!Client\b)|Identification::(?!Client\b)/,
    "app/helpers" => /Ledger::(?!Client\b)|Payments::(?!Client\b)|Identification::(?!Client\b)/
  }.freeze

  test "contexts reach each other only through the public clients" do
    offenses = []
    FORBIDDEN.each do |directory, pattern|
      Dir[Rails.root.join(directory, "**", "*.rb")].each do |path|
        File.readlines(path).each_with_index do |line, index|
          next if line.strip.start_with?("#")
          offenses << "#{path}:#{index + 1}: #{line.strip}" if line.match?(pattern)
          offenses << "#{path}:#{index + 1}: record_transaction" if line.include?("record_transaction") && directory != "app/contexts/ledger"
        end
      end
    end

    assert_empty offenses
  end
end
