class PaymentSweepJob < ApplicationJob
  queue_as :payments

  def perform
    Documents::PaymentSweep.new.enqueue_missing
  end
end
