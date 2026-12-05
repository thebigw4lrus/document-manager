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
end
