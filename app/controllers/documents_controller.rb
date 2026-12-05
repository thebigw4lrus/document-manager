class DocumentsController < ApplicationController
  include ActiveStorage::SetCurrent

  before_action :set_document, only: %i[ show kind close_file match pay file ]

  def index
    @documents = current_documents
    @balance = balance_for(current_customer)
  end

  def transactions
    @balance = balance_for(current_customer)
    @transactions = transactions_for(current_customer)
  end

  def show
    assign_document_back
    @balance = balance_for(current_customer)
    @candidates = Documents::Pipeline.new.candidates_for(@document)
  end

  def create
    return redirect_to(new_registration_path, alert: "Sign up before uploading an invoice.") unless current_customer
    return redirect_to(documents_path, alert: "Choose a PDF.") if params[:pdf].blank?

    result = Documents::Pipeline.new.submit(customer: current_customer, upload: params[:pdf])
    case result[:status]
    when "identifying"
      redirect_to document_path(result[:document])
    when "busy"
      redirect_to documents_path, alert: "Intake is busy. Nothing was stored."
    when "limited"
      redirect_to documents_path, alert: "The hourly upload allowance is used until #{result[:reset_at].strftime("%H:%M")}."
    else
      redirect_to documents_path, alert: result[:errors]&.to_sentence || "That file was not stored."
    end
  end

  def kind
    result = Documents::Pipeline.new.resolve_kind(
      @document,
      kind: params[:kind],
      amount_cents: cents_from(params[:amount]),
      currency: params[:currency].presence || "EUR",
      invoice_date: params[:invoice_date]
    )
    redirect_to document_path(@document), alert: ("That change was not applied." if result[:status] == "rejected")
  end

  def close_file
    result = Documents::Pipeline.new.close(@document)
    redirect_to document_path(@document), alert: ("Only a file that still needs a kind can be closed." if result[:status] == "rejected")
  end

  def match
    result = Documents::Pipeline.new.try_match(@document, transaction_id: params[:transaction_id])
    redirect_to document_path(@document), alert: ("That transaction does not match this invoice." if result[:status] == "rejected")
  end

  def pay
    result = Documents::Pipeline.new.pay(@document, idempotency_key: params[:idempotency_key])
    redirect_to document_path(@document), alert: ("This invoice cannot be paid." if result[:status] == "rejected")
  end

  def file
    redirect_to @document.pdf.url(disposition: "inline", expires_in: 5.minutes), allow_other_host: true
  end

  private
    def set_document
      @document = current_documents.find(params[:id])
    end

    def current_documents
      return Documents::Document.none unless current_customer

      Documents::Document.where(customer_id: current_customer.id).order(created_at: :desc)
    end

    def balance_for(customer)
      return unless customer

      Ledger::Client.new.balance(customer_id: customer.id)
    end

    def transactions_for(customer)
      return [] unless customer

      rows = Ledger::Client.new.transactions(customer_id: customer.id)
      invoices = Documents::Document.where(id: rows.filter_map { |row| row[:document_id] }).index_by(&:id)
      rows.map { |row| row.merge(invoice: invoices[row[:document_id]]) }
    end

    def cents_from(value)
      return nil if value.blank?

      (BigDecimal(value.to_s) * 100).round.to_i
    end
end
