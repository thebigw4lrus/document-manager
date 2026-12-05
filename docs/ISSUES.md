# Issues

Collected from use. The architecture stays the source of the rules. This file only records what is wrong.

No open issues.

## Fixed

### A payment the wallet cannot cover had no message

Paying an invoice larger than the wallet now says "The wallet does not cover this invoice. Nothing was paid." The invoice stays payable, Pay stays available, and the balance does not change.

### The invoice page stayed on "Payment is in progress" after a short wallet

The debit was refused and the list showed the wallet sentence, but the open invoice did not change until a reload. A refused debit finishes before the page is listening, and that update is not replayed. Connecting to the invoice now sends the settled page again.

### An open invoice had no back button

The invoice page offers Back. It returns to Transactions when that list opened the invoice, and to Invoices otherwise. Sign-up and password reset go back to Sign in. Sign in offers Back when another page in the app opened it.
