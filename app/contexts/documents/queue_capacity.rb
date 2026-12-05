module Documents
  class QueueCapacity < ApplicationRecord
    def self.reserve
      transaction do
        row = lock.find_by(singleton: true) || create!(singleton: true)
        row.lock!
        waiting = SolidQueue::Job.where(queue_name: "identification", finished_at: nil).count
        if waiting >= Documents.identification_queue_max
          { status: "busy" }
        else
          { status: "open", waiting: waiting }
        end
      end
    end
  end
end
