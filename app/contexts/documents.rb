module Documents
  IDENTIFICATION_WORKER_COUNT = 2
  HOURLY_SUBMIT_LIMIT = 10

  def self.table_name_prefix
    "documents."
  end

  def self.identification_queue_max
    IDENTIFICATION_WORKER_COUNT * 2
  end
end
