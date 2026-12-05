# Architecture

This document turns [the requirements](requirements/README.md) into a buildable shape. The product is one Rails 8 application with a server-rendered UI.

## Bounded contexts

Five bounded contexts. Each has one public client. A test fails if another context references its internal models. A link across contexts is a UUID, not a foreign key. Documents calls Identification, Ledger, and Payments. Ledger and Payments do not call each other.

```mermaid
flowchart LR
  Browser[Browser] --> Accounts
  Accounts --> Documents
  Documents --> Identification
  Documents --> Ledger
  Documents --> Payments
```

| Bounded context | Schema | Inside the boundary |
| --- | --- | --- |
| Accounts | `public` | User, session, customer, sign up, login, log off |
| Documents | `documents` | Intake, rate limit, PDF, accepted invoice facts, pipeline state, payment sequence |
| Identification | `identification` | Reading the PDF, the extractor result: kind, amount, currency, invoice date |
| Ledger | `ledger` | Wallet, transactions, automatic and manual matching, debit, outflow, and refund |
| Payments | `payments` | Sending the invoice amount and returning succeeded or failed |

## Jobs

Solid Queue stores its tables in this PostgreSQL. Two queues, each with its own worker pool:

| Queue | What its workers run |
| --- | --- |
| `identification` | The identification job. It reads the PDF and writes the extractor result in the `identification` schema. |
| `payments` | The payment sequence. It calls Ledger and Payments. It does not write their tables. |

Identification work cannot occupy the payments workers. The wallet, the extractor result, and the mock stay in their own schemas.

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

```text
submit(customer_id, pdf) ->
  document id, or rate_limited until reset_at

resolve_kind(document_id, kind) ->
  accepted kind

try_match(document_id, transaction_id) ->
  linked, or rejected

pay(document_id, idempotency_key) ->
  paying, or rejected
```

`submit` checks [intake limits](#intake-limits), stores one PDF, and enqueues a job on `identification`. `pay` accepts the attempt and enqueues the [payment sequence](#payment-sequence) on `payments`. It returns `paying`.

### PDF storage

Active Storage stores each PDF. PostgreSQL keeps the filename, byte size, checksum, and object key. The key is prefixed with `customer_id`. A PDF over 10 MB is rejected.

| Environment | `config.active_storage.service` | Bytes |
| --- | --- | --- |
| Development | `:local` | `storage/` |
| Test | `:test` | `tmp/storage/`, wiped with the suite |
| Production | `:amazon` | Private S3 bucket, via `aws-sdk-s3` |

The production app uses an AWS task role. The browser receives a short-lived signed URL, and only for the signed-in customer who owns the document. Development and test need no S3 credentials: the same Active Storage URL is served from disk by Rails. The test suite does not open a network connection for storage.

`file_ref` is the object key. The identification worker reads that object itself: from S3 in production, and from the local disk in development and test. It writes a temporary file, runs extraction on that file, and deletes the file when the job ends. The web process does not stream the PDF for identification.

### Intake limits

`submit` checks the identification queue, then the customer allowance. Both checks finish before the PDF is stored.

The queue check locks one capacity row and counts waiting jobs on `identification`, in that same database transaction. The maximum is twice the number of identification workers. At that maximum the request is refused, nothing is stored, and nothing is enqueued. The screen says intake is busy. The customer's hourly allowance is not spent. The `payments` queue is not counted. Two uploads cannot both take the last free place.

The customer allowance is a port inside this context, keyed by `customer_id`. A second account gets its own allowance.

```text
allow(customer_id) ->
  allowed, or limited until reset_at
```

The counter is a fixed window in the `documents` schema. `allow` locks the customer's row and increments it in that database transaction, so two uploads cannot both take the last slot. The allowance is 10 `submit` calls per customer per hour. A call counts even when the PDF is rejected afterward. A call that is already limited does not count again, stores nothing, and enqueues nothing. The screen shows `reset_at`.

Kind correction, manual matching, and payment do not pass through this limiter.

## Identification

The extractor and the classifier sit behind internal adapters.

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

Every wallet is addressed by `customer_id`.

```text
balance(customer_id) ->
  amount_cents, currency

match(customer_id, amount_cents, currency, direction, invoice_date) ->
  matched transaction id, or none

link(customer_id, document_id, transaction_id, amount_cents, currency, direction, invoice_date) ->
  linked, or rejected

debit(customer_id, document_id, amount_cents, currency, idempotency_key) ->
  refused, or debited with payment_id

settle(payment_id) ->
  succeeded with transaction_id

refund(payment_id) ->
  refunded

open_wallet(customer_id) ->
  wallet id
```

The wallet is one row per customer, with one currency. A transaction belongs to that wallet. Ledger entries are append-only. Each call follows [Payment consistency](#payment-consistency).

## Payments

Sends the invoice amount. It never reads or changes the wallet.

```text
send(payment_id, attempt, amount_cents, currency) ->
  succeeded or failed
```

The same `payment_id` and `attempt` return the original result. Version 1 is a mock that returns either result at random. Documents calls `send` from the [payment sequence](#payment-sequence).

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

## Frontend

The UI is server-rendered Rails with Hotwire. The browser talks only to Documents.

The screens are sign-up, login, log off, the document list, the transaction list, and one document page. Invoices and Transactions are sibling sections under Document Manager. The transaction list shows each movement and the invoice it matched. The document page shows the file, the accepted facts, the match, and a single next action. Pay is shown only when the document is `payable`. Choosing a kind and choosing a transaction happen on this page.

Sign-up, password reset, and the document page offer Back. Back is not the strong control. On the document page, Back returns to Transactions or Invoices, whichever opened the invoice, and otherwise to Invoices. Sign-up and password reset return to login. Login offers Back only when another page in the app opened it.

When a job changes the pipeline state, the document page replaces that part in place. It does not poll Ledger or Payments. `pay` returns while the document is `paying`. The page updates again when the job sets `matched` or `payable`. If that job finishes before the page is listening, the page receives the same replacement when it connects.

The interface should feel modern and fluent:

- One typeface, one accent color, and enough space that the next action is the only strong control. The layout uses daisyUI. Figtree stays the typeface, and the accent is daisyUI's primary color.
- A state change updates the place it happened. Upload, identification, and payment do not reload the whole application. Motion is short and only marks that change. Reduced motion keeps the change and drops the animation.
- The pipeline state is a sentence. Color does not carry the meaning alone. Amounts are shown with `Money#format`.

## Matching

Matching belongs to the ledger. When the pipeline enters `matching`, Documents calls `Ledger#match` with the accepted amount, currency, direction, and invoice date. Ledger applies the rules below and returns a transaction id or none. Documents records the pipeline state.

An existing transaction matches when all of these are true:

- it belongs to this customer's wallet
- it is not already linked to a document
- `amount_cents` is equal
- currency is equal
- direction is equal
- the transaction date and the invoice date are the same calendar day

One fit is linked and returned. The documents context does not ask the freelancer to confirm it.

Several fits return no automatic match. The freelancer may choose one of those transactions. `link` checks the same fields again and rejects any other transaction.

A unique constraint lets a transaction hold at most one `document_id`. Unlinked transactions are indexed by wallet, date, direction, currency, and `amount_cents`. `match` reads only that slice. A linked transaction leaves the index. `match` and `link` lock each candidate row with `SELECT … FOR UPDATE`, in id order, and check the rules again. The first commit keeps the link. A caller that finds the row already linked returns no match, and that invoice stays `payable` or `unmatched`.

No fit leaves a supplier invoice `payable` and a client invoice `unmatched`.

## Payment consistency

Money moves only inside the ledger. Documents never writes a balance. Each of `debit`, `settle`, and `refund` is one PostgreSQL transaction on the locked wallet row (`SELECT … FOR UPDATE`).

After every commit, for that customer:

- `balance_cents` equals the sum of the wallet's ledger entries. Under the wallet lock, a new entry sets `balance_cents` to its current value plus that entry. The write does not add up past entries.
- `balance_cents` is at least 0. The database check rejects a commit that would break this.
- An idempotency key has produced at most one debit. The same key returns the original result.
- The document has at most one payment in `debited`.

| Call | Written in that transaction |
| --- | --- |
| `debit` → `refused` | Nothing. The balance is below the invoice amount. |
| `debit` → `debited` | A debit for the invoice cents, and the payment row. |
| `settle` | The outflow transaction, the link to the document, and the payment marked `succeeded`. |
| `refund` | A credit for the same cents, and the payment marked `refunded`. |

Under the wallet lock, a second `settle` or `refund` for the same `payment_id` finds the payment already finished and returns that result. It writes nothing.

## Payment sequence

`pay` stores the idempotency key and sets the document to `paying` in one database transaction, and enqueues one job on the `payments` queue in that transaction. The request returns while the document is `paying`. The same key during `paying` returns `paying` and does not enqueue another job. If that transaction does not commit, the invoice stays `payable` and nothing is reserved.

The job runs the calls below. It claims the document before the first call and releases the claim when the run ends. A second run that finds the claim held stops. The claim is not an open transaction around `send`. A sweep may enqueue a job for a document still `paying` only when the `payments` queue has none for it. The sweep does not call Ledger or Payments. The job stores the `payment_id` and the `send` attempt on the document. Ledger and Payments do not continue the sequence. The screen shows `paying` until the job sets `matched` or `payable`.

1. `Ledger#debit`. `refused` leaves the invoice `payable` and stops. Nothing is reserved. The document page says the wallet does not cover the invoice and that nothing was paid. Pay remains available.
2. `Payments#send` for the stored attempt.
3. `succeeded` calls `Ledger#settle`. The outflow uses the payment date. Its link to the document is kept even when that date differs from the invoice date. The job sets `matched`.
4. `failed` follows [Payment failure](#payment-failure).

## Payment failure

The same job recovers a failed payment. Payments only returns `failed`. The ledger writes only when the job calls `refund`.

`failed` writes nothing in the ledger. The payment stays `debited`, and the reserved cents stay out of `balance_cents`. The job records that attempt and calls `send` for the next one, up to 3.

When attempt 3 has returned `failed`, the job calls `Ledger#refund`. That transaction writes a credit for the same cents and marks the payment `refunded`. The credit cancels the debit, so `balance_cents` is the balance from before the attempt. No outflow is written. The job sets `payable` only after `refund` commits. A new payment uses a new idempotency key and starts again at `debit`.

If the job stops while the document is still `paying`, the next run reads the stored key, `payment_id`, and attempt and continues the same path:

| Stored state | Next call |
| --- | --- |
| Debit not finished | `debit` with the same idempotency key. The ledger returns the original debit or `refused`. |
| Attempt not answered | `send` for that attempt. The same `payment_id` and attempt return the original result. |
| Attempt `failed`, and a later attempt remains | `send` for the next attempt. The cents stay reserved. |
| Attempt 3 `failed` | `refund`. |
| `settle` or `refund` rolled back | The same call again. The ledger payment is still `debited`. |

The job does not open a second debit. Ledger and Payments do not run it.

## Later extraction

Version 1 calls the clients above in process. A saga is introduced only when Identification, Ledger, or Payments leaves this application. Documents then becomes the orchestrator, and the payment sequence becomes a centralized saga over the payment topics below. The [payment failure](#payment-failure) job is what resumes a document left in `paying`.

The user account stays in this application. Extracted services receive `customer_id`. The identification message carries `file_ref`, and that service gets read access to the same bucket. Ledger and Payments still do not call each other.

Identification and matching topics replace those in-process calls. The payment topics are the saga steps.

Two extraction problems are recorded here and not decided yet. The saga consumers need to be partitioned by `document_id`, so one payment blocks only that document. Sign-up can no longer commit the user, the customer, and `open_wallet` in one database transaction. Creating the wallet needs its own retry.

| Topic | Payload |
| --- | --- |
| `identification.requested` | `document_id`, `customer_id`, `file_ref` |
| `identification.completed` | `document_id`, `kind`, `amount_cents`, `currency`, `invoice_date` |
| `ledger.match_requested` | `document_id`, `customer_id`, `amount_cents`, `currency`, `direction`, `invoice_date` |
| `ledger.match_completed` | `document_id`, `transaction_id` or empty |
| `ledger.debit_requested` | `document_id`, `customer_id`, `amount_cents`, `currency`, `idempotency_key` |
| `ledger.debit_completed` | `document_id`, `refused` or `payment_id` |
| `payments.send_requested` | `payment_id`, `attempt`, `amount_cents`, `currency` |
| `payments.send_completed` | `payment_id`, `attempt`, `succeeded` or `failed` |
| `ledger.settle_requested` | `payment_id` |
| `ledger.settled` | `payment_id`, `transaction_id` |
| `ledger.refund_requested` | `payment_id` |
| `ledger.refunded` | `payment_id` |
