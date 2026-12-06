# Document Manager

Accountants who close the books for freelancers need a record of financial activity they can stand behind. Document Manager is that record for the invoice, the match, and the wallet.

## The problem

A freelancer's financial activity is split across files and movements. The invoice is a PDF. The payment is a line in a wallet. An accountant is then asked to say, after the fact, what was owed, what was earned, and what was paid.

That reconstruction is where accuracy is lost. The amount on the page and the amount in the books differ. A supplier invoice is booked against the wrong day. A client invoice is treated as money going out. A payment is recorded twice, or left out when the provider fails. The activity happened. The books do not yet describe it precisely enough to trust.

## The solution

Document Manager attaches each invoice to the movement that explains it, while the file is still in front of the freelancer.

The freelancer uploads a PDF. The system reads whether it is a supplier invoice or a client invoice, and it reads the amount, the currency, and the date. It then looks for one unlinked transaction on that wallet for the same day, the same amount, and the same direction. One fit is linked. Several fits are offered for a choice. A supplier invoice with no fit can be paid from the wallet. The balance falls when the payment settles, and a failed send returns the reserved amount.

What the accountant sees is one activity: the document, the transaction it matched, and a wallet balance that equals the ledger. A file that cannot be read waits for a human kind, amount, and date, or it is closed as not an invoice. Matching and payment wait until those facts are accepted.

## Architecture

Version 1 is one Rails 8 application and one PostgreSQL database. The diagrams below are the decisions that keep that MVP correct under load, and the same seams a larger team uses to split it by domain.

### Contexts stay behind a client

```mermaid
flowchart LR
  Browser --> Documents
  subgraph db ["PostgreSQL, one schema each"]
    Accounts["Accounts"]
    Documents["Documents, orchestrator"]
    Identification["Identification"]
    Ledger["Ledger"]
    Payments["Payments"]
  end
  Accounts --> Documents
  Documents --> Identification
  Documents --> Ledger
  Documents --> Payments
```

Five contexts share the process and keep their own tables. Documents is the only orchestrator. Identification, the ledger, and payments meet it through a public client, linked by `customer_id` or a document UUID. A test fails when a controller, a job, or the documents context reaches past that client. Ledger and payments never call each other, so either one can leave the process on its own.

### The document journey

The pipeline moves one invoice through a few states.

```mermaid
flowchart LR
  upload["Upload"] --> identifying["Identifying"]
  identifying --> matching["Matching"]
  matching --> matched["Matched"]
  matching --> paying["Paying"]
  paying --> matched
```

Documents owns these state changes. A file that cannot be read waits for a kind, an amount, and a date, or it is closed. Matching asks the ledger for one unlinked transaction on the same day, for the same cents, currency, and direction. One fit is linked. No fit leaves a supplier invoice payable and a client invoice unmatched. Pay moves a payable supplier invoice to paying, then to matched when the payment settles, or back to payable when it is refunded. A kind correction releases the link and matches again. It stops while a payment is in progress, and after a payment has succeeded.

### Where the work runs

```mermaid
flowchart LR
  Web["Web machines"] --> PG[("PostgreSQL")]
  PG --> Ident["Identification pool"]
  PG --> Pay["Payments pool"]
  Ident --> S3[("Private S3")]
  Ident --> Cable["Websocket"]
  Pay --> Cable
```

The web tier is stateless and can add machines. Jobs stay in this PostgreSQL through Solid Queue, so workers scale onto another machine with no second broker. Identification and payments use separate queues and separate pools, so reading a PDF stays off the worker that moves money. Intake locks one capacity row, counts waiting identification jobs, and also locks that customer's hourly allowance. Both checks commit before the PDF exists. Bytes live in a private bucket, keyed by customer. The open page updates through Websocket when the job commits, including when the job finished before the browser subscribed.

### Money moves as an ACID ledger posting

```mermaid
flowchart TD
  pay["Pay records the idempotency key"] --> claim["Worker claims this invoice"]
  claim --> debit["Debit locks the wallet row"]
  debit -->|"balance too low"| unpaid["Payable. Nothing reserved"]
  debit -->|"cents reserved"| send["Send this attempt"]
  send -->|"succeeded"| settle["Settle writes the outflow"]
  send -->|"failed, a try remains"| send
  send -->|"third failure"| refund["Refund locks the wallet row"]
  settle --> matched["Matched"]
  refund --> restored["Payable. Balance restored"]
```

Debit, settle, and refund are an ACID ledger posting. One database transaction locks the wallet, appends the entry, and writes the new balance as the previous balance plus that entry, so the journal line and the balance commit together. An amount is integer cents plus an ISO currency. A check constraint rejects a balance below zero. The same idempotency key returns the original debit. The same payment attempt returns the original send. A finished payment returns its result and writes nothing, so a retry is safe. The claim stops a second run. If the worker stops midway, the next run continues from the stored attempt, and a sweep enqueues that run only when the payments queue has none for this invoice.

### A new domain attaches at the same seam

```mermaid
flowchart TB
  subgraph now ["Version 1, in process"]
    D["Documents"]
    D --> IC["Identification client"]
    D --> LC["Ledger client, matching included"]
    D --> PC["Payments client"]
  end
```

```mermaid
flowchart TB
  subgraph later ["As the team grows"]
    D2["Documents stays the orchestrator"]
    D2 -->|"identification topics"| IS["Identification service, including OCR"]
    D2 -->|"ledger topics"| LS["Ledger service"]
    D2 -->|"payment topics"| PP["Real payment provider"]
    D2 -.-> EX["Expenses, new schema and client"]
    D2 -.-> TX["Tax, new schema and client"]
  end
```

Each client is already the contract a future service would keep. Replacing the reader, extracting the ledger, or pointing payments at a real provider leaves the wallet rules and the pipeline in place. When a context leaves the process, the payment job becomes a saga with one topic per step: identify, match, debit, send, settle, refund. Payment consumers are partitioned by document, so one in-flight payment blocks only that invoice. A further domain arrives as another schema and another client, staffed by the people who join to own it.

QA accounts, the sample invoices, and how to run the suite are in [docs/QA.md](docs/QA.md). The full design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Guarantees under load and failure

| Non-functional requirement | What we implemented |
| --- | --- |
| Do not saturate the workers | A per-customer quota of ten uploads an hour, and a mutex on one capacity row. Intake counts unfinished identification jobs and refuses the upload at four, before the PDF is stored. |
| Keep money movements consistent | An ACID ledger posting. Debit reserves the cents or refuses when the wallet cannot cover them. Settle writes the outflow once. Refund returns the cents after the third failed send. A finished payment returns its result and writes nothing. |
| A retry must not do the work twice | The same idempotency key returns the original debit. The same payment attempt returns the original send. |
| One payment runs once | An advisory lock on the document. A second worker does not enter the sequence. |
| A crash must not leave a payment unfinished | The invoice state and the job commit in one transaction. Once a minute, a sweep enqueues an invoice that is still paying and has no job waiting. |
| Identification must not block payments | Two queues and two worker pools. Reading a PDF stays off the worker that moves money. |
| One movement belongs to one invoice | The ledger locks the candidate rows and a unique `document_id` rejects a second link. |
