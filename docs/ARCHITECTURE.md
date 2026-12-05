# Architecture

This document turns [the requirements](requirements/README.md) into a buildable shape. The product is one Rails application for a single freelancer. Two boundaries are drawn so they can leave the application later without rewriting the pipeline.

## Decisions

| Topic | Decision |
| --- | --- |
| Runtime | Ruby on Rails 8, server-rendered UI |
| Database | PostgreSQL. Money is integer minor units. Balances use row locks and constraints |
| Jobs | Solid Queue, in PostgreSQL, for pipeline steps and payment recovery |
| Process model | One application. Contexts talk through public clients |
| Later extraction | Identification becomes its own service. Wallet, transactions, and matching become another. The future interface for both is Kafka. Version 1 implements those contracts as method calls |
| Authentication | Rails 8 authentication generator and the `bcrypt` gem. The customer can sign up, log in, and log off |
| Customer | The signed-up user owns one `Customer` row and one wallet. The code does not assume a global wallet |
| Intake | One PDF is one invoice. A rate limiter in front of intake allows a fixed number of submissions per customer |
| Identification | Runs first. Unclear results are resolved in the UI. The freelancer can correct the kind |
| Matching | Amount, direction, and calendar date. An automatic match is applied without confirmation |
| No automatic match | The freelancer can choose a transaction. The same three fields are checked again |
| Payment | Offered only for an unmatched supplier invoice. The wallet is debited, then a mock provider is called. Failure retries, then refunds. Success writes the outflow transaction and links it |
| PDF storage | Active Storage. Production bytes live in a private S3 bucket. Development and test use the local disk service |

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

A visitor signs up, logs in, and logs off before any invoice screen is available. The signed-in user is the customer. The UI then talks only to the documents context. Every upload passes the per-customer rate limiter before a document is stored. Documents owns the pipeline and calls the other contexts. Identification never reads the wallet. The ledger never reads the PDF.

Each context has one public client. A test prevents other contexts from referencing its internal models. PostgreSQL schemas match the contexts: `documents`, `identification`, and `ledger`. Cross-context links store UUIDs. They are not foreign keys, so a later service split does not have to break constraints inside a schema.

## Authentication

Account access uses the ordinary Rails 8 stack, not a separate identity product.

| Piece | Role |
| --- | --- |
| `bcrypt` (`~> 3.1.7`) | The gem Rails uses for password hashing. `has_secure_password` stores a `password_digest` and checks the password |
| `bin/rails generate authentication` | The regular Rails generator. It adds the `User` and `Session` models, the login and log-off controllers, the signed session cookie, `Current`, and password reset |

The generator does not create a sign-up screen. A registration controller is added on the same `User` model so the customer can create an account. Sign up collects email address, password, password confirmation, and the freelancer's name. The name is what identification compares with the PDF. The password is never stored in plaintext.

Sign up writes three records in one database transaction:

1. A `User` in the public schema, with the email and password digest.
2. A `Customer` in the public schema, one-to-one with that user, holding the freelancer's name.
3. An empty wallet, through `Ledger::Client#open_wallet(customer_id)`.

If any step fails, none of the three remain. Logging in creates a `Session` row and sets the signed cookie from the Rails generator. Logging off deletes that session and clears the cookie. The other browsers stay signed in until they log off.

Every invoice, wallet, match, and payment route requires a signed-in user. Sign up, login, log off, and password reset stay open. `customer_id` on every later call is `Current.user.customer.id`.

The user account stays in this application when the ledger or identification is extracted. Those services keep receiving a `customer_id`. They do not learn email addresses or passwords.

## Contexts

### Documents

Owns intake, the stored PDF, the accepted invoice facts, and the pipeline state.

Public operations:

- `submit(customer_id, pdf)` asks the rate limiter for that customer, checks that the file is a single PDF, stores it, and enqueues identification. A limited customer gets no stored file and no pipeline run.
- `resolve_kind(document_id, kind)` records the freelancer's answer when identification is uncertain, or a later correction.
- `try_match(document_id, transaction_id)` asks the ledger to link a chosen transaction.
- `pay(document_id, idempotency_key)` asks the ledger to pay an unmatched supplier invoice.

Active Storage holds each PDF for this context. The rate limiter described below is the only component allowed to decide whether this customer may submit.

In production the bytes go to a private S3 bucket through the `aws-sdk-s3` gem, which is the storage gem Active Storage uses for S3. The app servers do not keep the file. A deploy or a second instance can still read it. PostgreSQL stores the Active Storage record only: filename, byte size, checksum, and the object key. The key is prefixed with `customer_id`.

The bucket is private. The browser receives a short-lived signed URL for the signed-in customer who owns that document. Bucket credentials stay in the environment. On AWS the app uses a task role, so it does not keep a long-lived access key.

Development and test do not need S3 or AWS credentials. The documents client is the same in every environment. The environment selects the Active Storage service, and `config/storage.yml` defines each one:

| Environment | `config.active_storage.service` | Where the bytes go |
| --- | --- | --- |
| Development | `:local` | Disk service, `storage/` in the app directory |
| Test | `:test` | Disk service, `tmp/storage/`, wiped with the suite |
| Production | `:amazon` | The private S3 bucket |

`submit` still attaches the PDF, and identification still opens it through the `file_ref`. On a machine without S3 those calls read and write the local folder. The test suite never opens a network connection for storage.

The screen uses one Active Storage URL. The disk service makes Rails serve the PDF. In production that same URL is a short-lived S3 signed URL. The view does not choose a service itself.

`file_ref` is the object key. Identification in this application reads the object through Active Storage, which follows the service for the current environment. When identification is extracted, the Kafka message carries the key, and that service gets read access to the same bucket. The ledger never receives the file.

### Identification

Owns OCR, text extraction, and classification. Callers pass a file reference and the freelancer's name. They receive a result. They do not choose an OCR library.

```text
identify(document_id, customer_id, file_ref) ->
  kind: supplier_invoice | client_invoice | uncertain
  amount_cents, currency, invoice_date
```

`uncertain` covers a file that is not an invoice, a kind the extractor cannot decide, and an amount or currency it cannot read. The extractor and the classifier sit behind internal adapters.

The identification schema stores what the extractor concluded. The documents schema stores the accepted facts. A correction in the UI changes the accepted facts and does not rewrite the extractor's result.

Direction is derived from the accepted kind:

| Accepted kind | Direction |
| --- | --- |
| Supplier invoice | Outflow. Money leaves the freelancer |
| Client invoice | Inflow. Money arrives for the freelancer |

### Ledger

Owns the wallet, transactions, matching, and payment settlement. Consistency for those records is guaranteed inside this client. Callers do not open ledger transactions themselves.

```text
balance(customer_id) ->
  amount_cents, currency

match(customer_id, amount_cents, currency, direction, invoice_date) ->
  matched transaction id, or none

link(customer_id, document_id, transaction_id, amount_cents, currency, direction, invoice_date) ->
  linked, or rejected

pay(customer_id, document_id, amount_cents, currency, idempotency_key) ->
  succeeded with transaction id, or refunded failure, or refused
```

The wallet is one row per customer in the ledger schema. Its currency is the only currency the product matches and pays. A transaction belongs to that wallet. Both stay in this context because they are expected to move together.

Ledger entries are append-only. The balance column moves in the same database transaction as the entry that explains it. `balance_cents >= 0` is a check constraint. A payment debits by locking the wallet row with `SELECT … FOR UPDATE`.

### Payment provider

The provider is a port implemented in the application by a mock. The mock returns success or failure at random. Only the ledger payment flow calls it. Replacing the mock does not change the wallet rules.

## Intake rate limiter

Intake has its own rate limiter, keyed by `customer_id` from the signed-in user. There is one freelancer today. The key is still the customer, so a second account would have a separate allowance.

The limiter is a port inside the documents context:

```text
allow(customer_id) ->
  allowed, or limited until reset_at
```

`submit` calls `allow` before it stores the PDF and before it enqueues identification. A `limited` result ends the request. Nothing is written to identification or the ledger.

The implementation is a fixed window in the `documents` schema. Each customer has a counter for the current window. `allow` locks that row, increments the counter when the window still has room, and commits that increment in the same database transaction. Two uploads arriving together cannot both take the last remaining slot.

The default allowance is 10 intake requests per customer per hour. Each call to `submit` consumes one request, including a call whose PDF is later rejected. Calls that are already limited do not consume another request.

The UI shows that the customer is rate limited and the time when submission opens again. Kind correction, manual matching, and payment do not pass through this limiter. It guards document intake only.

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

Matching starts only after an accepted kind exists. Paying starts only from `payable`: the accepted kind is a supplier invoice, and no transaction is linked. A client invoice never enters `paying`. A supplier invoice that already matched does not enter it either.

Kind correction is allowed from `matched`, `unmatched`, and `payable`. It clears the link and runs matching again. Correction is refused while a payment is in progress, and after a payment has succeeded.

`closed` is the end state for a file the freelancer says is not an invoice. Nothing is matched and nothing is paid.

## Matching rules

An existing transaction matches when all of these are true:

- it belongs to this customer's wallet
- it is not already linked to a document
- `amount_cents` is equal
- currency is equal
- direction is equal
- the transaction date and the invoice date are the same calendar day

If one transaction fits, the ledger links it and returns it. The documents context does not ask the freelancer to confirm that link.

If several fit, the ledger returns no automatic match. The freelancer can choose one of those transactions. `link` checks the same fields again and rejects anything that does not fit.

If none fit, a supplier invoice becomes payable. A client invoice stays unmatched, and the freelancer can try again when a new transaction exists.

## Payment

`pay` is idempotent on the idempotency key. A second call with the same key returns the original result and does not debit again. A document can have one payment in progress.

1. Lock the wallet. If the balance is below the invoice amount, return `refused` and do not call the provider. The invoice stays payable.
2. In that same database transaction, append a debit entry and store a payment row as `debited`.
3. Call the provider up to 3 times.
4. If a call succeeds, append the outflow transaction and link it to the document in one database transaction. The payment date is the transaction date. This link is the settlement match. It is written because the payment created the transaction, even though that date may differ from the invoice date.
5. If all 3 calls fail, append a refund entry for the same amount, in one database transaction, and return `refunded`. The invoice returns to payable. The freelancer can pay again. That starts a new idempotency key, a new debit, and a new provider attempt.

The provider call sits outside the database transaction that holds the wallet lock.

A recovery job scans payments left in `debited`. It resumes the provider attempts or, once those are exhausted, posts the refund. A crash after the debit cannot leave money outside the wallet without a settled transaction.

```mermaid
sequenceDiagram
  participant Documents
  participant Ledger
  participant Provider
  Documents->>Ledger: pay(idempotency key)
  Ledger->>Ledger: debit wallet
  loop up to 3 attempts
    Ledger->>Provider: send payment
  end
  alt provider succeeds
    Ledger->>Ledger: write outflow transaction and link it
    Ledger-->>Documents: succeeded
  else attempts exhausted
    Ledger->>Ledger: refund wallet
    Ledger-->>Documents: refunded
  end
```

## Future Kafka contracts

Version 1 does not run Kafka. The client methods above are the contracts a later producer and consumer must keep. Suggested topics:

| Topic | Payload |
| --- | --- |
| `identification.requested` | `document_id`, `customer_id`, `file_ref` |
| `identification.completed` | `document_id`, `kind`, `amount_cents`, `currency`, `invoice_date` |
| `ledger.match_requested` | `document_id`, `customer_id`, `amount_cents`, `currency`, `direction`, `invoice_date` |
| `ledger.match_completed` | `document_id`, `transaction_id` or empty |
| `ledger.payment_requested` | `document_id`, `customer_id`, `amount_cents`, `currency`, `idempotency_key` |
| `ledger.payment_settled` | `document_id`, `transaction_id`, `succeeded` or `refunded` |

Documents remains the consumer that advances pipeline state. The extracted services stay unaware of each other.

## UI

The interface is server-rendered and reads document state through the documents context. A visitor can sign up and log in. A signed-in customer can log off, upload a PDF, see the pipeline state, answer an uncertain kind, correct a kind, choose a transaction when nothing matched automatically, and pay when the invoice is payable. When the rate limiter refuses an upload, the screen says the customer is limited and when the next upload will be accepted. Wallet balance is shown from `Ledger::Client#balance`.

The screen stays on one document at a time: the file, the accepted facts, the match, and a single next action. Payable is the only state that shows payment.

## Defaults that the requirements leave open

| Default | Value |
| --- | --- |
| Intake rate limiter | 10 submit requests per customer per hour |
| PDF size | 10 MB |
| PDF bytes in production | Private S3 bucket, one object per invoice |
| PDF bytes in development | Active Storage disk service at `storage/`. No S3 and no AWS credentials |
| PDF bytes in test | Active Storage disk service at `tmp/storage/` |
| Provider attempts before refund | 3 |
| Match date | Same calendar day as the invoice date |
| Wallet currency | One currency on the customer wallet. A different currency on a PDF is `uncertain` |
