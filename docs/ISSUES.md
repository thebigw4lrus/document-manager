# Issues

Collected from use. The architecture stays the source of the rules. This file only records what is wrong.

## 1. A payment the wallet cannot cover has no message

Pay an invoice whose amount is larger than the wallet, for example `test_data/14-granite-works.pdf` (€9,000.00) on a QA account (€1,756.50).

The page says "Payment is in progress." and then returns to "No transaction matched. You can pay this supplier invoice." Pay is offered again. The wallet is unchanged. Nothing says the wallet was too small.

The debit is refused and the invoice is set back to payable. The job replaces the page in place, and that replacement has no sentence for a refused debit.

## 2. An open invoice has no back button

Open an invoice from the list or from a matched transaction. The page offers the text link "All invoices". There is no back button.

That link always goes to the invoice list. It does not return to Transactions when the invoice was opened from there. Sign-in, sign-up, and password reset also have no back control of their own.
