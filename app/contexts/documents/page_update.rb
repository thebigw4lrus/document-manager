module Documents
  class PageUpdate
    def self.broadcast(document)
      document.reload
      Turbo::StreamsChannel.broadcast_replace_to(
        document,
        target: ActionView::RecordIdentifier.dom_id(document),
        partial: "documents/document",
        locals: { document: document, candidates: Pipeline.new.candidates_for(document) }
      )
    end
  end
end
