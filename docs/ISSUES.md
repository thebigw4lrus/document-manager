# Issues

Collected from use. The architecture stays the source of the rules. This file only records what is wrong.

No open issues.

## Fixed

### A payment the wallet cannot cover had no message

Paying an invoice larger than the wallet now says "The wallet does not cover this invoice. Nothing was paid." The invoice stays payable, Pay stays available, and the balance does not change.

### An open invoice had no back button

The invoice page offers Back. It returns to Transactions when that list opened the invoice, and to Invoices otherwise. Sign-up and password reset go back to Sign in. Sign in offers Back when another page in the app opened it.
