# Document identification

## Goal

The first pipeline step decides what kind of document was received.

## Requirements

1. Identification runs after intake and before transaction matching.
2. The system identifies the document kind from the document itself.
3. The kinds the product must distinguish are:
   - supplier invoice
   - client invoice
4. The identified kind is kept with the document and is available to the matching step and the payment step.
5. Payment is allowed only after the document has been identified as a supplier invoice. A client invoice is never sent to payment on the basis of this step.

## Out of scope until decided

How identification is done, what happens when the kind is uncertain, and whether other document kinds exist are not decided. See [open questions](05-open-questions.md).
