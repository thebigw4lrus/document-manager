class InstallSolidQueue < ActiveRecord::Migration[8.1]
  def up
    body = File.read(Rails.root.join("db/queue_schema.rb"))
    body = body.sub(/\A.*\bdo\s*\n/, "")
    body = body.sub(/\nend\s*\z/, "\n")
    instance_eval(body)
  end

  def down
    %w[
      solid_queue_batch_executions
      solid_queue_batches
      solid_queue_blocked_executions
      solid_queue_claimed_executions
      solid_queue_failed_executions
      solid_queue_ready_executions
      solid_queue_recurring_executions
      solid_queue_scheduled_executions
      solid_queue_recurring_tasks
      solid_queue_pauses
      solid_queue_processes
      solid_queue_semaphores
      solid_queue_jobs
    ].each { |table| drop_table table, if_exists: true }
  end
end
