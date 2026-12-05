# Build plan

Three agents build the product in [the architecture](ARCHITECTURE.md). A design agent is not used. The visual rules in the Frontend section are the design. The agents share one Rails application, so more than three of them will collide on the Gemfile, the routes, and the migrations. A verification agent runs after Wave 3. It does not build.

## Agents

| Agent | Owns | Does not touch |
| --- | --- | --- |
| Ellis (Documents) | Rails app, auth, schemas, intake, identification, pipeline, both queues, the payment job, and the public client signatures | Ledger and Payments internals, visual design |
| Maren (Money) | Ledger and Payments behind those signatures: wallet, match, debit, settle, refund, and the mock `send` | Document pipeline, views |
| Noor (Frontend) | Sign-up, login, log off, the document list, and the document page | Identification, Ledger, and Payments. The browser calls only Documents |
| Vale (Verification) | The pass after Wave 3. Reports failures and stops | Product code |

Identification stays with the Documents agent. It is one job behind one client.

## Waves

### Wave 1. Ellis alone

Create the application and the empty boundaries.

- Rails 8, PostgreSQL, the schemas, auth, and a customer with an empty wallet.
- `money-rails`, Active Storage, and Solid Queue with the `identification` and `payments` queues.
- The Identification, Ledger, and Payments clients exist as signatures. Their methods return a fixed stub.
- A document can move through the pipeline states, including `paying`.

Wave 2 does not start until those client signatures and the pipeline states exist.

### Wave 2. All three agents

- The Money agent implements Ledger and Payments behind the signatures.
- The Frontend agent builds the screens against the pipeline states. It does not wait for real identification or real money.
- The Documents agent implements intake limits, the identification job, the match call, and the payment job.

The frontend is blocked only on these states existing: `identifying`, `needs_kind`, `payable`, `paying`, and `matched`.

### Wave 3. Ellis wires the real clients

Replace the stubs with the Money and Identification implementations. The Frontend agent connects the in-place page updates to those real state changes.

Each building agent tests its own boundary before this wave ends. The Money agent tests debit, match, settle, and refund. The Documents agent tests intake, identification, and the payment job. The Frontend agent tests the screens and the in-place updates.

### Verification

Vale did not write the code. Vale starts the application and walks the screens. The product is ready to try only after this pass.

- Sign up, log in, and log off.
- Upload a PDF and see the page move through identification without a full reload.
- A matched invoice stays matched, and Pay is not shown.
- An unmatched supplier invoice can be paid. The page shows `paying`, then `matched`, or returns to `payable` when every `send` fails.
- A further upload is refused when the identification queue or the hourly allowance is full.

The agent reports what failed and stops. It does not redesign the product.

## Out of this build

The saga, partitioning its consumers by `document_id`, a second database for Solid Queue, and creating the wallet in its own transaction after the ledger is extracted. Those stay in the Later extraction section.
