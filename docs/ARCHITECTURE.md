# Architecture

This document turns [the requirements](requirements/README.md) into a buildable shape. The product is one Rails 8 application with a server-rendered UI. Documents orchestrates the pipeline. Identification, and the ledger (wallet, transactions, and matching), are separate contexts so each can become a service later.

## Shape

```mermaid
flowchart LR
  Browser[Browser] --> Auth[Sign up, login, log off]
  Auth --> UI[Rails UI]
  UI --> RateLimiter[Rate limiter per customer]
  RateLimiter --> Documents
  Documents --> S3[Private S3 bucket]
  Documents --> Identification
  Documents --> Ledger
  Ledger --> Wallet[Wallet and transactions]
  Ledger --> Provider[Mock payment provider]
```

The UI calls the documents context. Documents calls identification and the ledger. Identification does not read the wallet. The ledger does not read the PDF. Each context has one public client, and a test fails if another context references its internal models. PostgreSQL schemas match the contexts: `documents`, `identification`, and `ledger`. A link across contexts is a UUID, not a foreign key.

Jobs run on Solid Queue, in PostgreSQL. They advance the pipeline and recover payments.

## Authentication

Account access is the Rails 8 authentication stack.

| Piece | Role |
| --- | --- |
| `bcrypt` (`~> 3.1.7`) | Password hashing through `has_secure_password`. The stored value is `password_digest` |
| `bin/rails generate authentication` | `User`, `Session`, login, log off, the signed session cookie, `Current`, and password reset |

A registration controller on the same `User` model handles sign up. The form collects email address, password, password confirmation, and the freelancer's name. Identification compares that name with the PDF.

Sign up writes three records in one database transaction. If any step fails, none remain:

1. A `User` in the public schema.
2. A `Customer` in the public schema, one-to-one with that user, holding the freelancer's name.
3. An empty wallet, through `Ledger::Client#open_wallet(customer_id)`.

Login creates a `Session` and sets the cookie. Log off deletes that session and clears the cookie. Sessions in other browsers stay until those browsers log off.

Every invoice, wallet, match, and payment route requires a signed-in user. Sign up, login, log off, and password reset stay open. `customer_id` on every later call is `Current.user.customer.id`.

## Documents

Owns intake, the stored PDF, the accepted invoice facts, and the pipeline state.

```text
submit(customer_id, pdf) ->
  document id, or rate_limited until reset_at

resolve_kind(document_id, kind) ->
  accepted kind

try_match(document_id, transaction_id) ->
  linked, or rejected

pay(document_id, idempotency_key) ->
  ledger result
```

`submit` calls the rate limiter, stores one PDF, and enqueues identification.

### PDF storage

Active Storage stores each PDF. PostgreSQL keeps the filename, byte size, checksum, and object key. The key is prefixed with `customer_id`. A PDF over 10 MB is rejected.

| Environment | `config.active_storage.service` | Bytes |
| --- | --- | --- |
| Development | `:local` | `storage/` |
| Test | `:test` | `tmp/storage/`, wiped with the suite |
| Production | `:amazon` | Private S3 bucket, via `aws-sdk-s3` |

The production app uses an AWS task role. The browser receives a short-lived signed URL, and only for the signed-in customer who owns the document. Development and test need no S3 credentials: the same Active Storage URL is served from disk by Rails. The test suite does not open a network connection for storage.

`file_ref` is the object key. Identification reads the file through Active Storage.

### Intake rate limiter

The limiter is a port inside this context, keyed by `customer_id`. A second account gets its own allowance.

```text
allow(customer_id) ->
  allowed, or limited until reset_at
```

The counter is a fixed window in the `documents` schema. `allow` locks the customer's row and increments it in that database transaction, so two uploads cannot both take the last slot. The allowance is 10 `submit` calls per customer per hour. A call counts even when the PDF is rejected afterward. A call that is already limited does not count again, stores nothing, and enqueues nothing. The screen shows `reset_at`.

Kind correction, manual matching, and payment do not pass through this limiter.

## Identification

Owns OCR, text extraction, and classification. The extractor and the classifier sit behind internal adapters.

```text
identify(document_id, customer_id, file_ref) ->
  kind: supplier_invoice | client_invoice | uncertain
  amount_cents, currency, invoice_date
```

`uncertain` means the file is not an invoice, the kind is unclear, the amount or currency cannot be read, or the currency is not the wallet currency. The freelancer then chooses the kind in the UI, or marks the file as not an invoice.

This schema stores what the extractor concluded. The documents schema stores the accepted facts. A correction changes the accepted facts and leaves the extractor result as it was.

| Accepted kind | Direction |
| --- | --- |
| Supplier invoice | Outflow. Money leaves the freelancer |
| Client invoice | Inflow. Money arrives for the freelancer |

## Ledger

Owns the wallet, transactions, matching, and payment settlement. Callers reach those records only through this client. Every wallet is addressed by `customer_id`.

```text
balance(customer_id) ->
  amount_cents, currency

match(customer_id, amount_cents, currency, direction, invoice_date) ->
  matched transaction id, or none

link(customer_id, document_id, transaction_id, amount_cents, currency, direction, invoice_date) ->
  linked, or rejected

pay(customer_id, document_id, amount_cents, currency, idempotency_key) ->
  succeeded with transaction id, or refunded failure, or refused

open_wallet(customer_id) ->
  wallet id
```

The wallet is one row per customer, with one currency. A transaction belongs to that wallet.

Ledger entries are append-only. The balance moves in the same database transaction as the entry that explains it. `balance_cents >= 0` is a check constraint. A debit locks the wallet row with `SELECT … FOR UPDATE`.

### Payment provider

A port implemented by a mock. The mock returns success or failure at random. Only the ledger payment flow calls it.

## Money

An amount is an integer number of cents plus an ISO currency code. Identification, matching, the wallet, ledger entries, and payment pass that pair and add or compare the integers.

The readable form is built when a person will see the amount. Rails uses the [`money`](https://github.com/RubyMoney/money) library through [`money-rails`](https://github.com/RubyMoney/money-rails):

```ruby
monetize :amount_cents

Money.from_cents(amount_cents, currency).format
# 124000 cents in EUR -> "€1,240.00"
```

`monetize` adds a `Money` object on the model. The column stays `amount_cents`. The screen and customer-facing messages use `format`. The ledger client returns `amount_cents` and `currency`.

## Pipeline

```mermaid
stateDiagram-v2
  [*] --> received
  received --> identifying
  identifying --> needs_kind: uncertain
  identifying --> matching: kind accepted
  needs_kind --> matching: freelancer chooses a kind
  matching --> matched: transaction found
  matching --> payable: supplier invoice, no transaction
  matching --> unmatched: client invoice, no transaction
  payable --> paying: freelancer pays
  paying --> matched: provider succeeded
  paying --> payable: retries exhausted, wallet refunded
  matched --> matching: kind corrected
  unmatched --> matching: kind corrected or try match
  payable --> matching: kind corrected or try match
  needs_kind --> closed: freelancer says it is not an invoice
```

Kind correction is allowed from `matched`, `unmatched`, and `payable`. It clears the link and runs matching again. It is refused while a payment is in progress, and after a payment has succeeded.

`closed` ends the pipeline. Nothing is matched and nothing is paid.

The screen shows one document: the file, the accepted facts, the match, and a single next action. The pay action is available only from `payable`.

## Matching

An existing transaction matches when all of these are true:

- it belongs to this customer's wallet
- it is not already linked to a document
- `amount_cents` is equal
- currency is equal
- direction is equal
- the transaction date and the invoice date are the same calendar day

One fit is linked and returned. The documents context does not ask the freelancer to confirm it.

Several fits return no automatic match. The freelancer may choose one of those transactions. `link` checks the same fields again and rejects any other transaction.

No fit leaves a supplier invoice `payable` and a client invoice `unmatched`.

## Payment

`pay` is idempotent on the idempotency key. The same key returns the original result and does not debit again. A document can have one payment in progress.

1. Lock the wallet. If `balance_cents` is below the invoice `amount_cents`, return `refused` and leave the invoice `payable`.
2. In that same database transaction, append a debit and store the payment as `debited`.
3. Release the lock, then call the provider up to 3 times.
4. If a call succeeds, append the outflow transaction and link it to the document in one database transaction. The transaction date is the payment date. This link is kept even when that date differs from the invoice date.
5. If all 3 calls fail, append a refund for the same cents in one database transaction and return `refunded`. The invoice returns to `payable`. Another attempt uses a new idempotency key.

A recovery job scans payments left in `debited`. It resumes the provider attempts or, once those are exhausted, posts the refund.

## Later extraction

Version 1 calls the clients above in process. The Kafka topics below are the same contracts when identification and the ledger leave the application. Documents stays the consumer that advances pipeline state. The extracted services do not call each other.

The user account stays in this application. Extracted services receive `customer_id`. The identification message carries `file_ref`, and that service gets read access to the same bucket.

| Topic | Payload |
| --- | --- |
| `identification.requested` | `document_id`, `customer_id`, `file_ref` |
| `identification.completed` | `document_id`, `kind`, `amount_cents`, `currency`, `invoice_date` |
| `ledger.match_requested` | `document_id`, `customer_id`, `amount_cents`, `currency`, `direction`, `invoice_date` |
| `ledger.match_completed` | `document_id`, `transaction_id` or empty |
| `ledger.payment_requested` | `document_id`, `customer_id`, `amount_cents`, `currency`, `idempotency_key` |
| `ledger.payment_settled` | `document_id`, `transaction_id`, `succeeded` or `refunded` |
