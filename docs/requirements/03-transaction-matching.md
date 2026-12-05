# Transaction matching

## Goal

After the document kind is known, the system tries to match the invoice with a transaction.

## Requirements

1. Matching runs only after identification has produced a document kind.
2. The system tries to match both supplier invoices and client invoices with a transaction.
3. A successful match links that invoice to that transaction.
4. The pipeline has an explicit unmatched outcome when no transaction matches.
5. An unmatched supplier invoice continues to the payment offer. An unmatched client invoice does not.
6. Transaction data shoulbe close to the wallet of the customer. Make sure both are isolated in the code as it could be extracted out to a service in the future. Clear and isolated contracts

## Out of scope until decided

What a transaction is, where transactions come from, and the rules that count as a match are not decided. See [open questions](05-open-questions.md).
