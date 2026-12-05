require "test_helper"

class DocumentUpdatesChannelTest < ActionCable::Channel::TestCase
  setup do
    @customer = create_customer
    stub_connection current_user: @customer.user
  end

  test "connecting after a short payment sends the wallet sentence" do
    document = payable_invoice
    document.update!(wallet_short: true)

    payloads = capture_broadcasts(document.to_gid_param) { subscribe_to(document) }

    assert_equal 1, payloads.size
    assert_includes payloads.first, "The wallet does not cover this invoice. Nothing was paid."
    assert_includes payloads.first, "No transaction matched. You can pay this supplier invoice."
  end

  test "a payment still in progress is not sent again" do
    document = payable_invoice
    document.update!(status: "paying", idempotency_key: "pay-1")

    assert_no_broadcasts(document.to_gid_param) { subscribe_to(document) }
  end

  test "an older invoice is not sent again" do
    document = payable_invoice
    document.update_columns(updated_at: 1.hour.ago)

    assert_no_broadcasts(document.to_gid_param) { subscribe_to(document) }
  end

  test "another customer's invoice is not sent" do
    document = payable_invoice
    stub_connection current_user: create_customer.user

    assert_no_broadcasts(document.to_gid_param) { subscribe_to(document) }
  end

  private
    def payable_invoice
      store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 900_000, currency: "EUR", invoice_date: Date.new(2026, 4, 13))
    end

    def subscribe_to(document)
      subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ document ])
    end
end
