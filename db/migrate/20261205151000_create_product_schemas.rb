class CreateProductSchemas < ActiveRecord::Migration[8.1]
  def up
    execute "CREATE SCHEMA IF NOT EXISTS documents"
    execute "CREATE SCHEMA IF NOT EXISTS identification"
    execute "CREATE SCHEMA IF NOT EXISTS ledger"
    execute "CREATE SCHEMA IF NOT EXISTS payments"

    create_table :customers, id: :uuid do |t|
      t.references :user, null: false, foreign_key: true, index: { unique: true }
      t.string :name, null: false
      t.timestamps
    end

    create_table "documents.documents", id: :uuid do |t|
      t.uuid :customer_id, null: false
      t.string :status, null: false
      t.string :kind
      t.integer :amount_cents
      t.string :currency
      t.date :invoice_date
      t.uuid :match_transaction_id
      t.uuid :payment_id
      t.string :idempotency_key
      t.integer :send_attempt, null: false, default: 0
      t.string :last_send_outcome
      t.string :claim_token
      t.datetime :claimed_at
      t.timestamps
    end
    add_index "documents.documents", :customer_id
    add_index "documents.documents", :status

    create_table "documents.allowances", id: :uuid do |t|
      t.uuid :customer_id, null: false
      t.datetime :window_started_at, null: false
      t.integer :request_count, null: false, default: 0
      t.timestamps
    end
    add_index "documents.allowances", :customer_id, unique: true

    create_table "documents.queue_capacities", id: :uuid do |t|
      t.boolean :singleton, null: false, default: true
      t.timestamps
    end
    add_index "documents.queue_capacities", :singleton, unique: true

    create_table "identification.results", id: :uuid do |t|
      t.uuid :document_id, null: false
      t.uuid :customer_id, null: false
      t.string :kind, null: false
      t.integer :amount_cents
      t.string :currency
      t.date :invoice_date
      t.text :excerpt
      t.timestamps
    end
    add_index "identification.results", :document_id, unique: true

    create_table "ledger.wallets", id: :uuid do |t|
      t.uuid :customer_id, null: false
      t.string :currency, null: false, default: "EUR"
      t.integer :balance_cents, null: false, default: 0
      t.timestamps
      t.check_constraint "balance_cents >= 0", name: "balance_cents_non_negative"
    end
    add_index "ledger.wallets", :customer_id, unique: true

    create_table "ledger.entries", id: :uuid do |t|
      t.references :wallet, type: :uuid, null: false, foreign_key: { to_table: "ledger.wallets" }
      t.uuid :payment_id
      t.integer :amount_cents, null: false
      t.string :kind, null: false
      t.datetime :created_at, null: false
    end

    create_table "ledger.transactions", id: :uuid do |t|
      t.references :wallet, type: :uuid, null: false, foreign_key: { to_table: "ledger.wallets" }
      t.uuid :document_id
      t.integer :amount_cents, null: false
      t.string :currency, null: false
      t.string :direction, null: false
      t.date :occurred_on, null: false
      t.datetime :created_at, null: false
    end
    add_index "ledger.transactions", :document_id, unique: true, where: "document_id IS NOT NULL", name: "index_ledger_transactions_on_document_id"
    add_index "ledger.transactions", [ :wallet_id, :occurred_on, :direction, :currency, :amount_cents ], where: "document_id IS NULL", name: "index_ledger_transactions_unlinked"

    create_table "ledger.payments", id: :uuid do |t|
      t.references :wallet, type: :uuid, null: false, foreign_key: { to_table: "ledger.wallets" }
      t.uuid :document_id, null: false
      t.string :idempotency_key, null: false
      t.integer :amount_cents, null: false
      t.string :currency, null: false
      t.string :status, null: false
      t.uuid :transaction_id
      t.timestamps
    end
    add_index "ledger.payments", [ :wallet_id, :idempotency_key ], unique: true, name: "index_ledger_payments_on_wallet_and_key"
    add_index "ledger.payments", :document_id, unique: true, where: "status = 'debited'", name: "index_ledger_payments_one_debited_document"

    create_table "payments.attempts", id: :uuid do |t|
      t.uuid :payment_id, null: false
      t.integer :attempt, null: false
      t.integer :amount_cents, null: false
      t.string :currency, null: false
      t.string :outcome, null: false
      t.datetime :created_at, null: false
    end
    add_index "payments.attempts", [ :payment_id, :attempt ], unique: true, name: "index_payments_attempts_on_payment_and_attempt"
  end

  def down
    drop_table "payments.attempts"
    drop_table "ledger.payments"
    drop_table "ledger.transactions"
    drop_table "ledger.entries"
    drop_table "ledger.wallets"
    drop_table "identification.results"
    drop_table "documents.queue_capacities"
    drop_table "documents.allowances"
    drop_table "documents.documents"
    drop_table :customers
    execute "DROP SCHEMA IF EXISTS payments"
    execute "DROP SCHEMA IF EXISTS ledger"
    execute "DROP SCHEMA IF EXISTS identification"
    execute "DROP SCHEMA IF EXISTS documents"
  end
end
