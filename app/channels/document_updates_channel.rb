class DocumentUpdatesChannel < ActionCable::Channel::Base
  extend Turbo::Streams::Broadcasts
  extend Turbo::Streams::StreamName
  include Turbo::Streams::StreamName::ClassMethods

  def subscribed
    if (stream_name = verified_stream_name_from_params).blank?
      reject
      return
    end

    stream_from stream_name
    Documents::PageUpdate.broadcast_on_connect(document_for(stream_name))
  end

  private
    def document_for(stream_name)
      gid = GlobalID.parse(stream_name)
      return unless gid&.model_name == "Documents::Document"

      customer = current_user&.customer
      return unless customer

      Documents::Document.find_by(id: gid.model_id, customer_id: customer.id)
    end
end
