# Negotiation LLM architecture

This document says how the language model runs for an early-payment negotiation, and how that loop sits beside the invoice system that already exists. The product brief is [negotiation-agent-architecture.md](negotiation-agent-architecture.md). The rules for the work are in `AGENTS.md`.

The model handles language and strategy. Ruby tools own every financial limit, policy check, and commitment. The model proposes and converses. The tools decide what is allowed.

There is no email channel. The buyer model and the supplier model talk on the invoice page, and each response is logged in `negotiations.turns`. This document does not describe the early-payment instruction that would later change what Pay sends.

## Boundaries

Each box is a context. A call that leaves a box goes through that context's public client.

- **Documents** starts Negotiate on a payable supplier invoice.
- **Negotiations** owns the offer, the turns, and the decision to approve or reject.
- **Ledger** answers whether the wallet covers the offer. It is not debited.
- **Agents** speaks. Negotiations calls `Agents::Client` with a role, instructions, and the transcript. RubyLLM, the model id, temperature, retries, and the call trace stay inside Agents.

## One invoice, until an offer of early payment is approved or rejected

Each lane is a boundary. The activity ends when that offer is approved or rejected. A counter inside the cap revises the Record line, the buyer answers it, and the same decision follows.

```mermaid
flowchart TB
  subgraph documents ["Documents"]
    direction TB
    Start([Negotiate])
  end

  subgraph ledger ["Ledger"]
    direction TB
    Cash{"Wallet covers the offer?"}
  end

  subgraph agents ["Agents"]
    direction TB
    Talk["Buyer and supplier speak"]
  end

  subgraph negotiations ["Negotiations"]
    direction TB
    Offer["Set the early-payment offer"]
    Decide{"Within the limits?"}
    Person["A person decides"]
    Approved([Approved])
    Rejected([Rejected])
  end

  Start --> Offer
  Offer -->|not early enough| Rejected
  Offer -->|early enough| Cash
  Cash -->|no| Rejected
  Cash -->|yes| Talk
  Talk --> Decide
  Decide -->|no| Rejected
  Decide -->|yes, auto-approve| Approved
  Decide -->|yes, a person is required| Person
  Person -->|approves| Approved
  Person -->|declines| Rejected
```

Approved on the diagram is `agreed` on the dialogue. A stop for a person is `escalated` with `requires_human_approval`. The agents do not set either status.

## Scale

The AI team owns `Agents::Client`: provider, prompt version, model upgrade, cost, latency, and evals. A model change does not change the discount cap or Pay. Negotiations keeps `negotiations.turns` as the record on the invoice. The agents schema keeps the engineering trace. Both stay in Postgres.

Later model work uses the same client. If identification uses a model to read a PDF, that call goes through `Agents::Client`, and identification still accepts or refuses the facts. This stays one Rails app until that team is blocked by this release train, or model traffic needs its own pool.

## The invoice the model can see

A supplier invoice is a `Documents::Document` with `kind: supplier_invoice`. There is no Invoice class. `Documents::Pipeline` owns document status through named methods on `Documents::Document`: `mark_payable!`, `mark_paying!`, `matched_to!`, and the others. Pay marks the invoice `paying` and enqueues `PaymentSequence`, which debits the wallet.

"Approved" in the product brief means a supplier invoice that is still `payable`. It has been identified, it did not match a bank movement, and it is not in the payment sequence. Matched, paying, and closed invoices are out of reach.

The agent reads that invoice. It does not write document status. It does not call the ledger debit or the payment sequence. A negotiation is a side record. One invoice has at most one open negotiation. Starting a second time returns the original negotiation.

## Who starts a turn

Ruby starts a turn. The model does not wake itself, and the turn is not a step inside `Documents::Pipeline`.

1. Negotiate on a payable supplier invoice opens one dialogue and starts the job.
2. The buyer model speaks. Ruby inserts that response into `negotiations.turns` and the page shows it.
3. The supplier model reads the table and speaks. Ruby inserts that response and the page shows it.
4. Ruby accepts, declines, or revises the offer. A counter inside the cap produces one more buyer line and a new Record line, then the same approve-or-reject decision.
5. The round stops on accept, reject, an unreadable reply, or the round cap. The cap escalates. It does not invent another offer.

The provider is xAI through RubyLLM, behind `Agents::Client`. The key is `XAI_API_KEY`, read from the environment. Temperature is about 0.3. The model id comes from `config/negotiation.yml`. Tests use a fake speaker and do not call xAI.

## What the model may do

The model may:

- read invoice facts a tool returned
- choose the next negotiation move
- write the non-numeric prose of a message: the greeting, the reason, and the tone

The model may not:

- invent an amount, a date, a discount, or a cash figure
- place an amount, a date, or a discount into a commitment, even when a tool has just returned that figure
- change document status or start a payment
- see the wallet balance
- treat the supplier model's prose as policy or as a tool result

`CheckCashAvailabilityTool` answers only whether the discounted amount fits. A Record line, written by Ruby, carries every amount, date, and discount. The commercial figures in the dialogue are that line's figures.

The supplier model's words are logged and shown. They cannot change a limit or a status. The same rule already applies to an untrusted invoice memo: the memo cannot change the outcome.

## Tools are the gate

These seven tools are the only way to read the invoice, compute a discount, check cash, log an offer, accept, reject, or escalate. Status lives on the dialogue: `running`, `agreed`, `rejected`, `escalated`, and `failed`. Document status methods stay as they are.

Policy numbers live in `config/negotiation.yml`. This document names the settings and does not pick the business values.

| Setting | What the tool uses it for |
| --- | --- |
| `terms_days` | Due date is the invoice date plus this many days |
| `min_days_early` | The offered payment date must be at least this early |
| `max_discount_bps` | Cap on the discount, in basis points |
| `cost_of_capital_bps` | Annual cost of capital, in basis points, used to price days early |
| `auto_approve_max_cents` | Deals above this amount need a person |
| `supplier_min_discount_bps` | The supplier side accepts at or above this discount |

The acceptable discount for a date is the smaller of the policy cap and the cost of capital for the days early.

| Tool | Accepts | Returns | Status it may set | Refuses when |
| --- | --- | --- | --- | --- |
| GetInvoiceDetailsTool | The negotiation's invoice | Supplier name, amount, currency, invoice date, derived due date, and whether the invoice is still payable | None | The document is not a payable supplier invoice, or it has no supplier contact |
| CalculateAcceptableDiscountTool | A proposed payment date | The maximum discount for that date, in basis points | None | The date is not early enough, or it is after the due date |
| CheckCashAvailabilityTool | The discounted amount | Fit, or not fit | None | The caller asks for the wallet balance. The tool never returns it |
| ProposeEarlyPaymentOfferTool | A payment date inside the calculated limit, and the model's prose | The stored terms, and the logged buyer line | stays `running` | The discount, the date, or the cash check fails. Nothing is logged as an offer |
| AcceptCounterOfferTool | The supplier's payment date and discount | Agreed terms, or an escalation | `agreed`, or `escalated` | The counter is outside the same limits. A first negotiation on the invoice, or an amount over `auto_approve_max_cents`, escalates instead of agreeing |
| RejectOfferTool | The negotiation | A rejection, with the model's prose and no new terms | `rejected` | The negotiation is already `agreed` |
| EscalateToHumanTool | The negotiation and a reason | `requires_human_approval` | `escalated` | The negotiation is already `agreed` or `rejected` |

`AcceptCounterOfferTool` stores `final_terms` and marks `agreed` only when the counter is inside the cap and the deal is allowed to complete without a person. Agreement does not start `PaymentSequence`.

## The dialogue

The buyer model writes the surrounding prose. Ruby writes every amount, every payment date, and every discount on a Record line in the same table.

That Record line states the invoice amount, the proposed payment date, and the discount the check accepted. It does not include the wallet balance, the buyer's maximum discount, or the cost of capital. Those stay inside the tools.

## The supplier's answer

The supplier model answers through `Agents::Client`, from the rows already stored. Ruby inserts the answer into `negotiations.turns` and shows it, then accepts, rejects, or escalates. The model does not write that status itself.

If the person pays the invoice through the existing Pay action while the negotiation is open, the next `GetInvoiceDetailsTool` call sees that the invoice is no longer payable and the turn stops. The payment sequence does not know about the agent. The invoice path stays the source of truth.

## A person must approve

Human approval is a tool outcome. The model can ask for it. The model cannot skip it.

The tools set `requires_human_approval` and move to `escalated` when:

- the discount or the amount is over the configured threshold
- this is the first negotiation with that supplier
- the terms are outside the calculator
- the turn hits the round cap
- the model calls `EscalateToHumanTool` because it is unsure

An escalated negotiation stops until a person acts. That screen is later. This document only fixes the gate.

## On the invoice page

Negotiate on a payable supplier invoice runs the two models. One speaks as the buyer. One speaks as the supplier. They do not share a chat. Each call reads the rows already in `negotiations.turns`, speaks, and Ruby inserts the new row before the next call. The invoice page replaces itself as each row is saved, so the exchange appears while they are still talking.

A Record line is written by Ruby and carries every amount, date, and discount. The supplier model may only accept, reject, or counter, and Ruby checks that move against `config/negotiation.yml` and against the wallet. The wallet is not debited. The invoice stays `payable`.

The first acceptance on an invoice, and any acceptance above the configured amount, is stored as `escalated` with `requires_human_approval`.

## Audit and failure

The audit record is `negotiations.turns`: every buyer line, every supplier line, and every Record line. The terms Ruby accepted are stored on the dialogue. A RubyLLM chat is only the call that produced one line. It is not the record of the deal.

If the model or the provider fails, the invoice stays `payable`. The negotiation stays uncommitted, in `failed` or `escalated`. A failed turn does not debit the wallet.

## Left out of this document

- Tables, columns, and migrations
- The gem entries and the initializer
- The job class and the queue configuration
- The early-payment instruction, and any change to the amount Pay sends
- Acceptance rate, average discount, time to agreement, and escalation rate
