require "test_helper"

class PaymentSequenceJobTest < ActiveSupport::TestCase
  setup do
    @customer = create_customer
    @document = store_document(
      @customer,
      status: "paying",
      kind: "supplier_invoice",
      amount_cents: 5_000,
      currency: "EUR",
      invoice_date: Date.new(2026, 4, 2),
      idempotency_key: "pay-claim"
    )
  end

  test "a second run stops while the claim is held" do
    k1, k2 = PaymentSequenceJob.claim_keys(@document.id)
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    other = PG.connect(dbname: config[:database], host: config[:host], port: config[:port], user: config[:username], password: config[:password])
    other.exec_params("SELECT pg_try_advisory_lock($1, $2)", [ k1, k2 ])

    PaymentSequenceJob.perform_now(@document.id)

    assert @document.reload.paying?
    assert_nil @document.payment_id
  ensure
    if other
      other.exec_params("SELECT pg_advisory_unlock($1, $2)", [ k1, k2 ])
      other.close
    end
  end

  test "the sweep only enqueues a missing payments job" do
    PaymentSequenceJob.perform_later(@document.id)
    assert_no_difference -> { enqueued_jobs.count { |job| job[:job] == PaymentSequenceJob } } do
      PaymentSweepJob.perform_now
    end

    clear_enqueued_jobs
    assert_enqueued_with(job: PaymentSequenceJob, args: [ @document.id ]) do
      Documents::PaymentSweep.new.enqueue_missing
    end
    assert_equal 0, Ledger::Entry.count
    assert_equal 0, Payments::Attempt.count
  end

  test "a rolled back pay stores nothing and enqueues nothing" do
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 5_000, currency: "EUR", invoice_date: Date.new(2026, 4, 2))
    previous = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue

    assert_no_difference -> { SolidQueue::Job.count } do
      Documents::Document.transaction do
        Documents::Pipeline.new.pay(document, idempotency_key: "rolled-back")
        raise ActiveRecord::Rollback
      end
    end

    assert document.reload.payable?
    assert_nil document.idempotency_key
    assert_equal 0, Ledger::Payment.count
  ensure
    ActiveJob::Base.queue_adapter = previous
  end
end
