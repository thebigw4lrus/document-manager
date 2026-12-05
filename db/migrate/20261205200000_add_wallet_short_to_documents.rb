class AddWalletShortToDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column "documents.documents", :wallet_short, :boolean, null: false, default: false
  end
end
