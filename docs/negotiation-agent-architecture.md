# Negotiation Agent Architecture
Early payment / dynamic discounting agent for supplier invoices

## Goal
Negotiate advance (early) payment on approved supplier invoices in exchange for a discount.  
The agent handles language, strategy, and conversation.  
**All financial limits, policy checks, and commitments are enforced in Ruby tools.**

## Core Principle
LLM proposes and converses.  
Tools decide what is allowed.

## Domain Integration
Builds on existing invoice management models (Invoice, Supplier, etc.).

### New / Extended Models
- **Negotiation**
  - belongs_to :invoice
  - belongs_to :supplier
  - belongs_to :chat (RubyLLM Chat)
  - status (AASM recommended): draft, offer_sent, counter_received, agreed, rejected, escalated
  - proposed_discount_pct, proposed_payment_date
  - final_terms (jsonb)
  - requires_human_approval (boolean)
  - timestamps + audit fields

- Link existing Invoice and Supplier as needed (has_many :negotiations)

## Agent
**NegotiationAgent** (RubyLLM)

- Low temperature (≈ 0.3)
- System instructions focused on professional, win-win negotiation within policy
- Tools listed below
- Persisted via RubyLLM Chat / Message for full audit trail

## Tools (must enforce business rules)
| Tool | Responsibility |
|------|----------------|
| GetInvoiceDetailsTool | Load invoice + supplier context |
| CalculateAcceptableDiscountTool | Pure Ruby: max discount based on days early, cost of capital, policy |
| CheckCashAvailabilityTool | Check treasury / cash position limits |
| ProposeEarlyPaymentOfferTool | Create Negotiation record, validate, send offer (email) |
| AcceptCounterOfferTool | Accept supplier counter if within limits |
| RejectOfferTool | Politely reject |
| EscalateToHumanTool | Flag for human approval (high value, first deal, out of policy) |

Never let the LLM invent or commit to numbers without going through these tools.

## Communication
- Primary: Email (Action Mailbox inbound + ActionMailer outbound)
- Later options: supplier portal or API for high-volume partners
- Supplier replies resume the same Negotiation / Chat

## Flow
1. Invoice approved and eligible → job starts NegotiationAgent
2. Agent analyzes via tools and decides whether to open negotiation
3. ProposeEarlyPaymentOfferTool creates record + sends email
4. Supplier reply arrives → process and resume agent turn
5. Agent counters, accepts, or escalates (always via tools)
6. On agreement:
   - Within auto-approval limits → mark agreed, create early payment instruction
   - Above thresholds → requires_human_approval = true, notify human
7. Full history persisted for audit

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
- Prefer AASM (or equivalent) for Negotiation status
- Do not commit secrets or hardcode policy numbers (use settings / config)

## Suggested Starting Scaffold
1. Negotiation model + migration + basic AASM
2. RubyLLM install / Chat linkage
3. NegotiationAgent skeleton
4. CalculateAcceptableDiscountTool + ProposeEarlyPaymentOfferTool
5. Minimal job to start a negotiation on an approved invoice
6. Basic mailer for outbound offer

## Evaluation Metrics (later)
- Acceptance rate
- Average discount captured
- Time to agreement
- Escalation rate
