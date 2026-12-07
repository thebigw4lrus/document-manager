# Negotiation Agent (Early Payment / Dynamic Discounting)

- Goal: Negotiate advance/early payment on approved supplier invoices in exchange for a discount.
- Architecture principle: LLM handles language and strategy; **all financial limits and policy checks live in Ruby tools**.
- A payable supplier invoice is the invoice. Negotiations owns the deal. The model call goes through `Agents::Client`.
- Tools must enforce: max acceptable discount, cash availability, approval thresholds.
- Human-in-the-loop required for high-value deals or first negotiations with a supplier.
- Dialogue status is `running`, `agreed`, `rejected`, `escalated`, or `failed`.
- No email. The buyer model and the supplier model talk in real time on the invoice. Each response is a row in `negotiations.turns`.
- Full conversation + tool call history must be persisted for audit.
- Full design reference: docs/negotiation-agent-architecture.md and docs/negotiation-llm-architecture.md
- Do not break existing invoice management. Prefer small, focused changes.
