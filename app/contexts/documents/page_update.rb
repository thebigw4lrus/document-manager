module Documents
  class PageUpdate
    # A refused debit can finish before the browser subscribes. Solid Cable does not
    # replay that message, so a settled invoice from this window is sent again on connect.
    IN_PROGRESS = %w[received identifying matching paying].freeze
    CONNECT_WINDOW = 15.seconds

    def self.broadcast(document)
      document.reload
      Turbo::StreamsChannel.broadcast_replace_to(
        document,
        target: ActionView::RecordIdentifier.dom_id(document),
        partial: "documents/document",
        locals: { document: document, candidates: Pipeline.new.candidates_for(document) }
      )
    end

    def self.broadcast_on_connect(document)
      return if document.nil?
      return if IN_PROGRESS.include?(document.status)
      return if document.updated_at.before?(CONNECT_WINDOW.ago)

      broadcast(document)
    end
  end
end
