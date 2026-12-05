# Open questions

These points were not part of the request. They should be answered before the product is built.

## Intake

- Which file types can be submitted?
  only PDF
- Is one document one invoice, or can a file contain several?
  one document, one invoice
- Who is the user of the UI, and is there more than one customer or company?
  only one customer. A freelancer

## Identification

- What should happen when the document is not an invoice, or the kind is unclear?
  Ask to the customer via UI. 
- Should a person be able to correct the identified kind?
  Yes

## Transactions

- Where do transactions come from?
  Transaction is a table of the service
- Which fields are compared when matching an invoice to a transaction (amount, counterparty, date, invoice number, direction)?
  Amount, direction, date.
- Can a person confirm or reject a suggested match?
  no, if no suggested match, the customer should be able to try to match it

## Payment

- What does paying mean here: record a payment, or send money through a payment provider?
  debit the money from the customer wallet and send the money via a payment provider. The system should be resilient and consistent, if the payment is rejected the debitted amount should be refunded.
- Who is “the customer” that is offered the payment: the account holder who owes the supplier?
  Yes
- What should happen to the invoice and the ledger after a payment succeeds or fails?
  If fails retry. If succeeded to match with the transaction that was gnerated
