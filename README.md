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

**Decision.** Five contexts share the process and keep their own tables. Documents is the only orchestrator. Identification, the ledger, and payments meet it through a public client, linked by `customer_id` or a document UUID. A test fails when a controller, a job, or the documents context reaches past that client. Ledger and payments never call each other, so either one can leave the process on its own.

### The invoice has one owner for its state

```mermaid
flowchart TD
  upload["Upload accepted"] --> identifying["Identifying"]
  identifying -->|"kind, amount, currency, date"| matching["Matching"]
  identifying -->|"unreadable, or another currency"| needs["Needs a kind"]
  needs -->|"facts entered"| matching
  needs -->|"not an invoice"| closed["Closed"]
  matching -->|"one transaction"| matched["Matched"]
  matching -->|"supplier, no fit"| payable["Payable"]
  matching -->|"client, no fit"| unmatched["Unmatched"]
  payable -->|"Pay"| paying["Paying"]
  paying -->|"settled"| matched
  paying -->|"refunded"| payable
  matched -.->|"kind corrected"| matching
  unmatched -.->|"link, or kind corrected"| matching
  payable -.->|"kind corrected"| matching
```

**Decision.** Documents owns the pipeline. The ledger owns the match rule: same wallet, same day, same cents, same currency, same direction, and still unlinked. One fit is linked under a row lock. Several fits wait for a choice. Kind correction releases the link and matches again. It stops while a payment is in progress, and after a payment has succeeded.

### Work splits before the data does

```mermaid
flowchart TB
  Browser --> Web["Web machines"]
  Web -->|"upload"| Gate{"Queue depth and hourly allowance"}
  Gate -->|"over the cap"| Refuse["Refuse. The PDF is never stored"]
  Gate -->|"within the cap"| Save["Store the PDF and enqueue"]
  Web -->|"pay"| Pay["Mark paying and enqueue, one transaction"]
  Save --> S3[("Private S3")]
  Save --> PG[("PostgreSQL")]
  Pay --> PG
  PG --> Ident["Identification pool"]
  PG --> PayW["Payments pool"]
  Ident -->|"read the object"| S3
  Ident --> Cable["Solid Cable"]
  PayW --> Cable
  Cable -->|"replace the open invoice"| Browser
```

**Decision.** The web tier is stateless and can add machines. Jobs stay in this PostgreSQL through Solid Queue, so workers scale onto another machine with no second broker. Identification and payments use separate queues and separate pools, so reading a PDF stays off the worker that moves money. Intake locks one capacity row, counts waiting identification jobs, and also locks that customer's hourly allowance. Both checks commit before the PDF exists. Bytes live in a private bucket, keyed by customer. The open page updates through Solid Cable when the job commits, including when the job finished before the browser subscribed.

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

**Decision.** Debit, settle, and refund are an ACID ledger posting. One database transaction locks the wallet, appends the entry, and writes the new balance as the previous balance plus that entry, so the journal line and the balance commit together. An amount is integer cents plus an ISO currency. A check constraint rejects a balance below zero. The same idempotency key returns the original debit. The same payment attempt returns the original send. A finished payment returns its result and writes nothing, so a retry is safe. The claim stops a second run. If the worker stops midway, the next run continues from the stored attempt, and a sweep enqueues that run only when the payments queue has none for this invoice.

### A new domain attaches at the same seam

```mermaid
flowchart TB
  subgraph now ["Version 1, in process"]
    D["Documents"]
    D --> IC["Identification client"]
    D --> LC["Ledger client, matching included"]
    D --> PC["Payments client"]
  end
  subgraph later ["As the team grows"]
    D2["Documents stays the orchestrator"]
    D2 -->|"identification topics"| IS["Identification service, including OCR"]
    D2 -->|"ledger topics"| LS["Ledger service"]
    D2 -->|"payment topics"| PP["Real payment provider"]
    D2 -.-> EX["Expenses, new schema and client"]
    D2 -.-> TX["Tax, new schema and client"]
  end
  PC ==> D2
```

**Decision.** Each client is already the contract a future service would keep. Replacing the reader, extracting the ledger, or pointing payments at a real provider leaves the wallet rules and the pipeline in place. When a context leaves the process, the payment job becomes a saga with one topic per step: identify, match, debit, send, settle, refund. Payment consumers are partitioned by document, so one in-flight payment blocks only that invoice. A further domain arrives as another schema and another client, staffed by the people who join to own it.

QA accounts, the sample invoices, and how to run the suite are in [docs/QA.md](docs/QA.md). The full design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
