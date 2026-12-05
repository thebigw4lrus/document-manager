class IdentifyDocumentJob < ApplicationJob
  queue_as :identification

  def perform(document_id)
    document = Documents::Document.find(document_id)
    return unless document.identifying?

    result = Identification::Client.new.identify(
      document_id: document.id,
      customer_id: document.customer_id,
      file_ref: document.file_ref
    )
    Documents::Pipeline.new.apply_identification(document, result)
    Documents::PageUpdate.broadcast(document)
  end
end
