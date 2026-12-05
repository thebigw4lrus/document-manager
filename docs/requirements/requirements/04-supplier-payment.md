# Supplier payment

## Goal

When a supplier invoice does not match a transaction, the customer can pay it.

## Requirements

1. Payment is offered only when both of these are true:
   - the document was identified as a supplier invoice
   - the matching step found no transaction
2. The customer can choose to pay that invoice from the product.
3. A client invoice does not get a payment offer, whether or not it matched a transaction.
4. A supplier invoice that already matched a transaction does not get a payment offer.
5. The customer have its wallet in the codebase and when a payment takes place, the money is debitted from its wallet. if the payment fails the money should go back. The system should be consistent and integrity is a key requirement
6. Isolate the wallet customer as it can be extracted to another service in the future. Make sure it has its own interfaces and behind that interface, the consintency is guaranteed
7. Mimic a payment provider within the APP. mock it and randomly return success or failure.

## Out of scope until decided

The payment method, what “paid” means in the ledger, and what the customer sees after paying are not decided. See [open questions](05-open-questions.md).
