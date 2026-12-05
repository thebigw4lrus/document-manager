# Document manager requirements

The product receives an invoice through the UI, identifies what kind of invoice it is, and then tries to match it with a transaction. When a supplier invoice has no matching transaction, the customer can pay it.

These notes record only what is already decided. Open points are in [open questions](05-open-questions.md).

## Pipeline

The steps run in this order. A later step does not start before the previous one has a result.

1. [Receive the document](01-document-intake.md) through the UI.
2. [Identify the document kind](02-document-identification.md).
3. [Match the document with a transaction](03-transaction-matching.md).
4. [Offer payment](04-supplier-payment.md) when the document is a supplier invoice and no transaction matched.

## Document kinds in scope

| Kind | Meaning in this product |
| --- | --- |
| Supplier invoice | An invoice the customer owes. Payment is offered when it does not match a transaction. |
| Client invoice | An invoice issued to a client. It is identified and matched. Payment is not offered for it. |

## Requirement index

| File | Covers |
| --- | --- |
| [01-document-intake.md](01-document-intake.md) | Receiving the invoice in the UI |
| [02-document-identification.md](02-document-identification.md) | Deciding the document kind |
| [03-transaction-matching.md](03-transaction-matching.md) | Linking the invoice to a transaction |
| [04-supplier-payment.md](04-supplier-payment.md) | Paying an unmatched supplier invoice |
| [05-open-questions.md](05-open-questions.md) | Decisions still needed |
