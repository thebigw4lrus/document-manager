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

Version 1 is one Rails 8 application and one PostgreSQL database. It is an MVP with the seams of a larger system already in the code, so a growing team can split it by domain without rewriting the money path.

Five bounded contexts share the process and keep separate schemas: accounts, documents, identification, ledger, and payments. A context calls another only through a public client. The link between them is a `customer_id` or a document UUID. A test fails if documents, jobs, or controllers reach past those clients into another context's models. Ledger and payments do not call each other. Documents is the orchestrator.

Money is an integer number of cents plus an ISO currency. Ledger entries are append-only. `debit`, `settle`, and `refund` each run in one database transaction that locks the wallet row. The balance written under that lock is the previous balance plus the new entry, and a check constraint rejects a balance below zero. The same idempotency key returns the original debit. The same payment attempt returns the original provider result. A second settle or refund finds the payment already finished and writes nothing. The web tier can add machines. The ledger stays one consistent place.

Slow work runs on workers. Solid Queue stores jobs in this same PostgreSQL, so another machine can run workers with no second data store. Identification and payments are separate queues and separate worker pools, so reading a PDF stays off the worker that moves money. Before a PDF is stored, intake locks a capacity row and counts waiting identification jobs. Past that cap the upload is refused and nothing is enqueued. Each customer also has an hourly allowance, incremented under a row lock in the same transaction as the decision.

Production PDFs live in a private S3 bucket. PostgreSQL stores the checksum and an object key prefixed with the customer. The browser receives a short-lived signed URL, and only for the customer who owns the file. The identification worker reads the object itself. The open invoice updates in place over Solid Cable when the job commits a new state, including when the job finished before the browser subscribed.

The payment path is already a recoverable workflow. Pay records an idempotency key, marks the invoice paying, and enqueues one job in that same transaction. The job debits the wallet, sends the amount, then settles an outflow or refunds after three failures. A claim stops a second run of the same invoice. If the job stops midway, the next run continues from the stored attempt. A sweep enqueues that continuation only when the payments queue has no job for the invoice.

Those boundaries are how the product grows with the team. Identification can be replaced by a stronger reader, including OCR, while the wallet stays as it is. The ledger, including matching, can leave this application behind the client it already exposes. Payments can be swapped from the version-1 provider for a real one, and the balance still changes only in the ledger. When a context leaves the process, Documents stays the orchestrator and the payment job becomes a saga, one topic per step. Those topics are already named. Payment consumers would be partitioned by document, so one in-flight payment blocks only that invoice. A further domain, such as expenses or tax, arrives as another schema and another client, owned by the people who join to build it.

QA accounts, the sample invoices, and how to run the suite are in [docs/QA.md](docs/QA.md). The full design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
