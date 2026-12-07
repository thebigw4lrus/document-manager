# Negotiation Agent Architecture
Early payment / dynamic discounting agent for supplier invoices

## Goal
Negotiate advance (early) payment on approved supplier invoices in exchange for a discount.  
The agent handles language, strategy, and conversation.  
**All financial limits, policy checks, and commitments are enforced in Ruby tools.**

## Core Principle
LLM proposes and converses.  
Tools decide what is allowed.

## Boundaries
Two contexts sit beside the invoice workflow. The activity, the lanes, and the path to approved or rejected are in [negotiation-llm-architecture.md](negotiation-llm-architecture.md).

- **Negotiations** owns the deal: the offer, the turns, the outcome, and whether a person must approve.
- **Agents** owns the model call. Negotiations asks for words through `Agents::Client`. RubyLLM stays behind that client.
- **Documents** starts Negotiate on a payable supplier invoice and does not own the talk.
- **Ledger** answers whether the wallet covers the offer. The dialogue does not debit it.

A context crosses one of these boundaries only through the public client. The link is a UUID.

## Dialogue
- One open dialogue for a payable supplier invoice (`Documents::Document`).
- `negotiations.turns` stores every buyer line, supplier line, and Record line.
- Status: `running`, `agreed`, `rejected`, `escalated`, `failed`.
- `terms` (jsonb) holds the offer Ruby accepted. `requires_human_approval` marks a deal a person must decide.
- No RubyLLM chat association. A chat is one model call inside Agents, not the record of the deal.

## Tools (must enforce business rules)
| Tool | Responsibility |
|------|----------------|
| GetInvoiceDetailsTool | Load invoice + supplier context |
| CalculateAcceptableDiscountTool | Pure Ruby: max discount based on days early, cost of capital, policy |
| CheckCashAvailabilityTool | Check treasury / cash position limits |
| ProposeEarlyPaymentOfferTool | Create the dialogue, validate the offer, and log it in the turns table |
| AcceptCounterOfferTool | Accept supplier counter if within limits |
| RejectOfferTool | Politely reject |
| EscalateToHumanTool | Flag for human approval (high value, first deal, out of policy) |

Never let the LLM invent or commit to numbers without going through these tools.

## Communication
There is no email. On Negotiate, a buyer model and a supplier model talk in real time on the invoice page. Each response is inserted into `negotiations.turns` as it is produced, and the page shows that row immediately. Ruby checks every accept, counter, and reject before the dialogue moves on.

## Flow
The activity diagram in the LLM document is the source for this path. In short: Negotiate sets the early-payment offer, the wallet must cover it, the two models speak, and Negotiations approves or rejects. A first deal, or a deal over the configured amount, stops for a person before it can be approved. The turns table is the whole conversation.

## Human-in-the-Loop
Required when:
- Discount or amount exceeds configured thresholds
- First negotiation with a supplier
- Unusual terms or agent uncertainty

## Constraints & Non-Negotiables
- Monetary and policy decisions live only in tools
- Prefer small, focused changes that do not break existing invoice management
- Use existing codebase style and patterns
- Full conversation + tool call history must be auditable
- Dialogue status stays `running`, `agreed`, `rejected`, `escalated`, or `failed`
- Do not commit secrets or hardcode policy numbers (use settings / config)

## Suggested Starting Scaffold
1. Dialogue, turns, and status
2. `Agents::Client`, with RubyLLM behind it
3. Negotiation runner that asks that client for words
4. CalculateAcceptableDiscountTool + ProposeEarlyPaymentOfferTool
5. Minimal job to start a negotiation on an approved invoice
6. Negotiate on the invoice page, with each response logged in the turns table

## Evaluation Metrics (later)
- Acceptance rate
- Average discount captured
- Time to agreement
- Escalation rate
