require "test_helper"

class DocumentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @customer = create_customer
    sign_in_as(@customer.user)
  end

  test "uploading a pdf opens that invoice" do
    post documents_path, params: { pdf: uploaded_pdf }

    document = Documents::Document.order(:created_at).last
    assert_redirected_to document_path(document)
    follow_redirect!
    assert_response :success
  end

  test "open pdf redirects to the stored file" do
    document = store_document(@customer, status: "payable", kind: "supplier_invoice", amount_cents: 100, currency: "EUR", invoice_date: Date.new(2026, 4, 2))

    get file_document_path(document)

    assert_response :redirect
    assert_match %r{/rails/active_storage/}, response.location
  end
end
