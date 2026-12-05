# Document Manager

One freelancer uploads an invoice PDF. The app reads it, decides whether it is a supplier invoice or a client invoice, and looks for a transaction on the same day for the same amount. A supplier invoice with no match can be paid from the wallet.

This file is the QA guide. Accounts, movements, and the text inside the PDFs are defined in `lib/qa.rb`.

## What you need

- Ruby 3.3.12, the version in `.ruby-version`
- PostgreSQL, running locally, with your operating-system user allowed to create databases
- Google Chrome, for the browser tests
- Bundler

The development database is `document_manager_development`. The test database is `document_manager_test`. Both use the local PostgreSQL socket.

## Set up from scratch

From the repository root:

```sh
bin/setup --skip-server
bin/rails db:seed
```

`bin/setup --skip-server` installs gems, creates the development database, and runs the migrations. `bin/rails db:seed` then creates the QA accounts, funds each wallet, records the transactions, and writes the PDFs in `test_data/`. Seeding runs only in development. Running it again does not add a second copy of a transaction.

Start the app:

```sh
bin/dev
```

Open http://127.0.0.1:3000. If that port is already in use, start with `PORT=3001 bin/dev` and open port 3001 instead.

`bin/dev` starts the web process, the stylesheet watcher, and the job workers. The job workers have to be running. Uploading an invoice stays on "Reading the invoice." until the identification worker finishes, and Pay stays on "Payment is in progress." until the payments worker finishes.

## Sign in

Password for every QA account: `password`

The freelancer name on every QA account is Ada Lovelace. The PDFs are addressed to that name. A different name makes these files come back as uncertain.

| Email | Wallet before anyone pays |
| --- | --- |
| ada@localhost.test | €1,756.50 |
| qa.one@localhost.test | €1,756.50 |
| qa.two@localhost.test | €1,756.50 |
| qa.three@localhost.test | €1,756.50 |

Each account has its own wallet and its own copy of the transactions, so people can test at the same time. Each account accepts 10 uploads an hour. There are 14 files, so use a second account to continue in the same hour. Seeding again does not clear that hourly count. `bin/rails db:reset` does, because it rebuilds the development database and then seeds it.

A successful Pay lowers that account's wallet and uses up a matching transaction when one was linked. Seeding again leaves the spent balance as it is. `bin/rails db:reset` rebuilds every QA wallet at €1,756.50 and removes invoices uploaded on this machine.

Sign-up still works, and a new account starts with an empty wallet. Use a seeded account to walk the files in `test_data/`.

## Upload

On the invoice list, click **Upload invoice**. That opens the file dialog. Choose one PDF from `test_data/`. The form sends the file when you choose it. The page then opens that invoice and replaces the sentence in place when the worker finishes.

The €2,000.00 inflow on 1 March 2026 only funds the wallet. It is not on an invoice date. A supplier invoice is money out. A client invoice is money in. One unlinked transaction on the same day, for the same amount, in EUR, is linked. Two transactions that both fit are left for you to choose. A transaction that has been linked is no longer offered to the next upload.

## What each file should do

| File | What you should see |
| --- | --- |
| 01-paper-co.pdf | Supplier, Paper Co, 2 April 2026, €150.00. Matched. |
| 02-northwind-tools.pdf | Supplier, Northwind Tools, 3 April 2026, €240.00. No match. Pay it. The wallet can cover it. |
| 03-harbor-studio.pdf | Supplier, Harbor Studio, 4 April 2026, €89.50. Matched. |
| 04-northwind.pdf | Client, Northwind, 5 April 2026, €320.00. Matched. |
| 05-bright-and-co.pdf | Client, Bright & Co, 6 April 2026, €75.00. No match. Pay is absent. |
| 06-field-goods.pdf | Supplier, Field Goods, 7 April 2026, €1,240.00. Matched. |
| 07-metro-print.pdf | Supplier, Metro Print, 8 April 2026, €60.00. No match. A €60.00 outflow exists on 7 April. Pay it. |
| 08-oak-lane.pdf | Client, Oak Lane, 9 April 2026, €500.00. Matched. |
| 09-cedar-labs.pdf | Supplier, Cedar Labs, 10 April 2026, €42.00. Two outflows fit. Link one, or pay. |
| 10-westmill.pdf | Client, Westmill, 11 April 2026, €210.00. No match. The same day has a €200.00 inflow. Pay is absent. |
| 11-studio-notes.pdf | Not an invoice. Enter a kind, an amount, and a date, or choose "This is not an invoice". |
| 12-foreign-supply.pdf | Supplier, Foreign Supply, 14 April 2026, 100.00 USD. The wallet is EUR, so the page asks for a kind. |
| 13-west-dock.pdf | Client, West Dock, 12 April 2026, €180.00. Two inflows fit. Link one. Pay is absent. |
| 14-granite-works.pdf | Supplier, Granite Works, 13 April 2026, €9,000.00. No match. Pay is offered. The wallet cannot cover it. The page says the wallet does not cover the invoice and that nothing was paid. The invoice stays payable and the balance stays put. |

Sentences on the invoice page:

| Sentence | Meaning |
| --- | --- |
| Reading the invoice. | The identification worker has the file. |
| Matched to a transaction. | One transaction was linked. Pay is absent. |
| No transaction matched. You can pay this supplier invoice. | Payable. Pay is the strong button. |
| No transaction matched this client invoice. | Unmatched. Pay is absent. Link a transaction when several fit. |
| This file needs a kind, an amount, and a date. | The file was unreadable, or the currency is not EUR. |
| Payment is in progress. | The payments worker has the invoice. |
| Closed. This file is not an invoice. | Closed from the kind screen. |
| The wallet does not cover this invoice. Nothing was paid. | Payable, after Pay, when the balance is too small. The open invoice changes to this sentence on its own. Pay stays available. |

Back on an invoice returns to Transactions when the invoice was opened from that list, and to Invoices otherwise. The invoice page also keeps All invoices. Sign-up and password reset go back to Sign in.

While an invoice is payable you can also correct the kind. After a payment has succeeded, that correction is gone. Correcting a matched invoice releases its transaction and matches again with the new facts.

In the running app, Pay tries the provider up to three times and each try succeeds or fails at random. Three failures return the invoice to payable and put the reserved amount back in the wallet. You can Pay again. The browser tests script those outcomes so success and failure are each checked on purpose.

The list shows the wallet. The hourly limit, when you hit it, says the allowance is used until a time. A full identification queue says "Intake is busy. Nothing was stored." That queue holds four waiting jobs, so the browser test is the practical way to see it.

**Forgot password?** always confirms that instructions were sent, including for an unknown email. Development does not deliver that message to an inbox. The browser suite covers the reset, a bad link, and a mismatched confirmation.

## Seed again

```sh
bin/rails db:seed
```

This rewrites the PDFs in `test_data/` and fills in any missing QA account or missing transaction. It leaves uploaded invoices, spent balances, linked transactions, and the hourly upload count as they are.

To throw away the development database and seed a clean QA set:

```sh
bin/rails db:reset
```

## Automated tests

The test database is separate. These commands sign up their own users and fund those wallets from `lib/qa.rb`. They do not log in as the seeded accounts.

```sh
bin/rails test
bin/rails test:system
```

`bin/rails test` runs the model and controller tests. `bin/rails test:system` runs the browser tests:

- `test/system/qa_paths_test.rb` walks sign-up, password reset, every invoice file, linking, kind entry, closing a file, kind correction, a settled payment, a refunded payment, and a payment the wallet cannot cover
- `test/system/verification_test.rb` walks log off, log in, the hourly upload cap, and a full identification queue
- `test/system/invoice_page_test.rb` checks that identification and payment replace the open invoice in place

Google Chrome has to be installed. The system tests start their own server. Leave `bin/dev` running if you are also clicking through the app. It uses a different port.

This checks that the seed file loads in the test environment and creates no QA accounts there:

```sh
env RAILS_ENV=test bin/rails db:seed:replant
```

## Run QA

Prompt `run QA`, or use `/run-qa`. That skill installs gems if needed, prepares the development database, seeds the QA accounts, and runs `bin/rails test`, the test-environment seed check, and `bin/rails test:system`. It leaves the development database in place and does not start `bin/dev`.
