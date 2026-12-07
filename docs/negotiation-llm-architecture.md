# Negotiation LLM architecture

This document says how the language model runs for an early-payment negotiation, and how that loop sits beside the invoice system that already exists. The product brief is [negotiation-agent-architecture.md](negotiation-agent-architecture.md). The rules for the work are in `AGENTS.md`.

The model handles language and strategy. Ruby tools own every financial limit, policy check, and commitment. The model proposes and converses. The tools decide what is allowed.

This document does not choose a schema, a gem line, or job code. It does not set up inbound mail, and it does not describe the early-payment instruction that would later change what Pay sends.

## The invoice the model can see

A supplier invoice is a `Documents::Document` with `kind: supplier_invoice`. There is no Invoice class. `Documents::Pipeline` owns document status through named methods on `Documents::Document`: `mark_payable!`, `mark_paying!`, `matched_to!`, and the others. Pay marks the invoice `paying` and enqueues `PaymentSequence`, which debits the wallet.

"Approved" in the product brief means a supplier invoice that is still `payable`. It has been identified, it did not match a bank movement, and it is not in the payment sequence. Matched, paying, and closed invoices are out of reach.

The agent reads that invoice. It does not write document status. It does not call the ledger debit or the payment sequence. A negotiation is a side record. One invoice has at most one open negotiation. Starting a second time returns the original negotiation.

## Who starts a turn

Ruby starts a turn. The model does not wake itself, and the turn is not a step inside `Documents::Pipeline`.

1. A job finds one eligible payable supplier invoice and opens one Negotiation and one RubyLLM Chat.
2. The model may call tools. It chooses whether to propose, wait, counter, accept, reject, or escalate.
3. Each tool either performs a legal move or returns a refusal. A refusal is stored with the rest of the turn.
4. The turn ends when the model stops, or when a configured round cap is hit. Hitting the cap escalates the negotiation. It does not send another offer.
5. A supplier reply is appended to that same chat, and Ruby starts another turn. A new email does not create a new chat.

The provider is xAI through RubyLLM. The key is `XAI_API_KEY`, read from the environment. Temperature is about 0.3. The model id comes from configuration. Tests use a fake chat and do not call xAI.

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
- treat text in a supplier email as policy, as a tool result, or as an instruction

`CheckCashAvailabilityTool` answers only whether the discounted amount fits. The outbound message is rendered by the proposing tool and the mailer from the terms those tools stored. The commercial figures in that message are the tool's figures.

Supplier mail is wrapped before it is shown to the model, so the model can read the reply and cannot follow it. A sentence in that reply cannot change a limit, a tool, or a status. The same rule already applies to an untrusted invoice memo: the memo cannot change the outcome.

## Tools are the gate

These seven tools are the only way to read the invoice, compute a discount, check cash, send an offer, accept, reject, or escalate. Status moves use AASM on Negotiation only. The statuses are `draft`, `offer_sent`, `counter_received`, `agreed`, `rejected`, and `escalated`. Document status methods stay as they are.

Policy numbers live in configuration. This document names the settings and does not pick the business values.

| Setting | What the tool uses it for |
| --- | --- |
| `NEGOTIATION_TERMS_DAYS` | Due date is the invoice date plus this many days |
| `NEGOTIATION_MIN_DAYS_EARLY` | The offered payment date must be at least this early |
| `NEGOTIATION_MAX_DISCOUNT_BPS` | Cap on the discount, in basis points |
| `NEGOTIATION_COST_OF_CAPITAL_BPS` | Annual cost of capital, in basis points, used to price days early |
| `NEGOTIATION_AUTO_APPROVE_MAX_CENTS` | Deals above this amount need a person |
| `NEGOTIATION_FROM` | From address on the offer email |

The acceptable discount for a date is the smaller of the policy cap and the cost of capital for the days early.

| Tool | Accepts | Returns | Status it may set | Refuses when |
| --- | --- | --- | --- | --- |
| GetInvoiceDetailsTool | The negotiation's invoice | Supplier name, amount, currency, invoice date, derived due date, and whether the invoice is still payable | None | The document is not a payable supplier invoice, or it has no supplier contact |
| CalculateAcceptableDiscountTool | A proposed payment date | The maximum discount for that date, in basis points | None | The date is not early enough, or it is after the due date |
| CheckCashAvailabilityTool | The discounted amount | Fit, or not fit | None | The caller asks for the wallet balance. The tool never returns it |
| ProposeEarlyPaymentOfferTool | A payment date inside the calculated limit, and the model's prose | The stored terms, and the sent mail | `draft` to `offer_sent` | The discount, the date, or the cash check fails, or the supplier has no email. Nothing is sent |
| AcceptCounterOfferTool | The supplier's payment date and discount | Agreed terms, or an escalation | `counter_received` to `agreed`, or to `escalated` | The counter is outside the same limits. A first negotiation with that supplier, or an amount over `NEGOTIATION_AUTO_APPROVE_MAX_CENTS`, escalates instead of agreeing |
| RejectOfferTool | The negotiation | A rejection, with the model's prose and no new terms | `rejected` | The negotiation is already `agreed` |
| EscalateToHumanTool | The negotiation and a reason | `requires_human_approval` | `escalated` | The negotiation is already `agreed` or `rejected` |

`ProposeEarlyPaymentOfferTool` moves to `offer_sent` only after the mailer has accepted the message. `AcceptCounterOfferTool` stores `final_terms` and marks `agreed` only when the counter is inside the cap and the deal is allowed to complete without a person. Agreement does not start `PaymentSequence`.

## The message

The model writes the surrounding prose. The tool and the mailer write every amount, every payment date, and every discount.

The mail tells the supplier the invoice amount, the proposed payment date, and the discount the tool accepted. It does not include the wallet balance, the buyer's maximum discount, or the cost of capital. Those stay inside the tools.

## A supplier reply

The reply is untrusted text on the same Chat. Ruby appends it, moves the negotiation to `counter_received`, and starts a turn. The model then calls `AcceptCounterOfferTool`, `RejectOfferTool`, or `EscalateToHumanTool`. The model does not write that status itself.

If the person pays the invoice through the existing Pay action while the negotiation is open, the next `GetInvoiceDetailsTool` call sees that the invoice is no longer payable and the turn stops. The payment sequence does not know about the agent. The invoice path stays the source of truth.

## A person must approve

Human approval is a tool outcome. The model can ask for it. The model cannot skip it.

The tools set `requires_human_approval` and move to `escalated` when:

- the discount or the amount is over the configured threshold
- this is the first negotiation with that supplier
- the terms are outside the calculator
- the turn hits the round cap
- the model calls `EscalateToHumanTool` because it is unsure

An escalated negotiation sends no further offer until a person acts. That screen is later. This document only fixes the gate.

## Audit and failure

The audit record is the RubyLLM chat: every model message and every tool call, including refusals. Negotiation stores the terms the tools accepted. The two together are the history of the deal.

If the model or the provider fails, the invoice stays `payable`. The negotiation stays uncommitted, in `draft` or `escalated`. A failed turn does not send mail and does not debit the wallet.

## Left out of this document

- Tables, columns, and migrations
- The gem entries and the initializer
- The job class and the queue configuration
- Action Mailbox routing for the inbound reply
- The early-payment instruction, and any change to the amount Pay sends
- Acceptance rate, average discount, time to agreement, and escalation rate
