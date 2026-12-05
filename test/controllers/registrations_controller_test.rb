require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "sign up opens an empty wallet and signs in" do
    assert_difference -> { User.count }, 1 do
      post registration_path, params: {
        user: {
          email_address: "ada@example.com",
          name: "Ada Lovelace",
          password: "password",
          password_confirmation: "password"
        }
      }
    end

    user = User.find_by!(email_address: "ada@example.com")
    assert_redirected_to root_path
    assert user.customer
    balance = Ledger::Client.new.balance(customer_id: user.customer.id)
    assert_equal 0, balance[:amount_cents]
    assert_equal "EUR", balance[:currency]
    assert cookies[:session_id]
  end

  test "a mismatched password leaves no user and no wallet" do
    assert_no_difference [ -> { User.count }, -> { Ledger::Wallet.count } ] do
      post registration_path, params: {
        user: {
          email_address: "ada@example.com",
          name: "Ada Lovelace",
          password: "password",
          password_confirmation: "different"
        }
      }
    end
    assert_response :unprocessable_entity
  end
end
