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
| Customer | One freelancer, stored as a `Customer` row with a wallet. The code does not assume a global wallet |
| Intake | One PDF is one invoice. Intake is rate-limited per customer |
| Identification | Runs first. Unclear results are resolved in the UI. The freelancer can correct the kind |
| Matching | Amount, direction, and calendar date. An automatic match is applied without confirmation |
| No automatic match | The freelancer can choose a transaction. The same three fields are checked again |
| Payment | Offered only for an unmatched supplier invoice. The wallet is debited, then a mock provider is called. Failure retries, then refunds. Success writes the outflow transaction and links it |

## Shape

```mermaid
flowchart LR
  UI[Rails UI] --> Documents
  Documents --> Identification
  Documents --> Ledger
  Ledger --> Wallet[Wallet and transactions]
  Ledger --> Provider[Mock payment provider]
```

The UI talks only to the documents context. Documents owns the pipeline and calls the other contexts. Identification never reads the wallet. The ledger never reads the PDF.

Each context has one public client. A test prevents other contexts from referencing its internal models. PostgreSQL schemas match the contexts: `documents`, `identification`, and `ledger`. Cross-context links store UUIDs. They are not foreign keys, so a later service split does not have to break constraints inside a schema.

## Contexts

### Documents

Owns intake, the stored PDF, the accepted invoice facts, and the pipeline state.

Public operations:

- `submit(customer_id, pdf)` checks the per-customer rate limit, checks that the file is a single PDF, stores it, and enqueues identification.
- `resolve_kind(document_id, kind)` records the freelancer's answer when identification is uncertain, or a later correction.
- `try_match(document_id, transaction_id)` asks the ledger to link a chosen transaction.
- `pay(document_id, idempotency_key)` asks the ledger to pay an unmatched supplier invoice.

Active Storage holds the PDF inside this context. The rate limit is a count of submissions per customer in a time window, stored in PostgreSQL. The default window is 10 submissions per hour.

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

The interface is server-rendered and reads document state through the documents context. The freelancer can upload a PDF, see the pipeline state, answer an uncertain kind, correct a kind, choose a transaction when nothing matched automatically, and pay when the invoice is payable. Wallet balance is shown from `Ledger::Client#balance`.

The screen stays on one document at a time: the file, the accepted facts, the match, and a single next action. Payable is the only state that shows payment.

## Defaults that the requirements leave open

| Default | Value |
| --- | --- |
| Upload rate | 10 PDFs per customer per hour |
| PDF size | 10 MB |
| Provider attempts before refund | 3 |
| Match date | Same calendar day as the invoice date |
| Wallet currency | One currency on the customer wallet. A different currency on a PDF is `uncertain` |
