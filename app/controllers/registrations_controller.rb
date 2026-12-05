class RegistrationsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  before_action :prepare_account_back, only: %i[ new create ]

  def new
    @user = User.new
  end

  def create
    @user = User.new(registration_params.except(:name))
    if registration_params[:name].blank?
      @user.errors.add(:name, "can't be blank")
      render :new, status: :unprocessable_entity
      return
    end

    User.transaction do
      @user.save!
      customer = @user.create_customer!(name: registration_params[:name])
      Ledger::Client.new.open_wallet(customer_id: customer.id)
      start_new_session_for(@user)
    end

    redirect_to root_path
  rescue ActiveRecord::RecordInvalid
    render :new, status: :unprocessable_entity
  end

  private
    def prepare_account_back
      assign_account_back(new_session_path)
    end

    def registration_params
      params.require(:user).permit(:email_address, :password, :password_confirmation, :name)
    end
end
