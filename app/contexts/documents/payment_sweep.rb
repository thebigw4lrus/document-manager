module Documents
  class PaymentSweep
    def enqueue_missing
      Document.paying.find_each do |document|
        next if PaymentSequenceJob.pending_for?(document.id)

        PaymentSequenceJob.perform_later(document.id)
      end
    end
  end
end
