class PaymentSequenceJob < ApplicationJob
  queue_as :payments

  def self.pending_for?(document_id)
    adapter = ActiveJob::Base.queue_adapter
    if adapter.is_a?(ActiveJob::QueueAdapters::TestAdapter)
      adapter.enqueued_jobs.any? { |job| job[:job] == self && job[:args] == [ document_id ] }
    else
      SolidQueue::Job.where(class_name: name, finished_at: nil).where("arguments LIKE ?", "%#{document_id}%").exists?
    end
  end

  def self.claim_keys(document_id)
    hex = document_id.delete("-")
    [ hex[0, 8].to_i(16) & 0x7fffffff, hex[8, 8].to_i(16) & 0x7fffffff ]
  end

  def perform(document_id)
    document = Documents::Document.find(document_id)
    return unless document.paying?

    with_claim(document) do
      Documents::Pipeline.new.run_payment(document)
      Documents::PageUpdate.broadcast(document)
    end
  end

  private
    def advisory(function_name, k1, k2)
      sql = Documents::Document.sanitize_sql_array([ "SELECT #{function_name}(?, ?)", k1, k2 ])
      Documents::Document.connection.select_value(sql)
    end

    def with_claim(document)
      k1, k2 = self.class.claim_keys(document.id)
      got = advisory("pg_try_advisory_lock", k1, k2)
      return unless got

      Documents::Document.where(id: document.id).update_all(claim_token: "#{k1}-#{k2}", claimed_at: Time.current)
      begin
        yield
      ensure
        Documents::Document.where(id: document.id, claim_token: "#{k1}-#{k2}").update_all(claim_token: nil, claimed_at: nil)
        advisory("pg_advisory_unlock", k1, k2)
      end
    end
end
