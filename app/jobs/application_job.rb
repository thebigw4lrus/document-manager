class ApplicationJob < ActiveJob::Base
  # The job row is inserted in the caller's database transaction.
  self.enqueue_after_transaction_commit = false

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
