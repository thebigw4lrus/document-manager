module ProductHelper
  def create_customer(name: "Ada Lovelace", email: nil)
    user = User.create!(
      email_address: email || "ada-#{SecureRandom.hex(4)}@example.com",
      password: "password",
      password_confirmation: "password"
    )
    customer = user.create_customer!(name: name)
    Ledger::Client.new.open_wallet(customer_id: customer.id)
    customer
  end

  def uploaded_pdf(name: "invoice.pdf", body: "%PDF-1.4\n")
    file = Tempfile.new([ "invoice", ".pdf" ])
    file.binmode
    file.write(body)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "application/pdf", true, original_filename: name)
  end

  def store_document(customer, status: "needs_kind", **attrs)
    document = Documents::Document.new({ customer_id: customer.id, status: "received" }.merge(attrs.except(:status)))
    document.pdf.attach(io: StringIO.new("%PDF-1.4\n"), filename: "invoice.pdf", content_type: "application/pdf", key: "#{customer.id}/#{SecureRandom.uuid}")
    document.save!
    document.update!(status: status)
    document
  end
end
