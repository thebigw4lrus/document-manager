# Issues

Collected from use. The architecture stays the source of the rules. This file only records what is wrong.

## 1. An open invoice has no back button

Open an invoice from the list or from a matched transaction. The page offers the text link "All invoices". There is no back button.

That link always goes to the invoice list. It does not return to Transactions when the invoice was opened from there. Sign-in, sign-up, and password reset also have no back control of their own.

## Fixed

### A payment the wallet cannot cover had no message

Paying an invoice larger than the wallet now says "The wallet does not cover this invoice. Nothing was paid." The invoice stays payable, Pay stays available, and the balance does not change.
