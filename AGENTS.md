# Negotiation Agent (Early Payment / Dynamic Discounting)

- Goal: Negotiate advance/early payment on approved supplier invoices in exchange for a discount.
- Architecture principle: LLM handles language and strategy; **all financial limits and policy checks live in Ruby tools**.
- Builds on existing Invoice and Supplier models.
- Key new model: Negotiation (linked to Invoice, Supplier, and RubyLLM Chat).
- Tools must enforce: max acceptable discount, cash availability, approval thresholds.
- Human-in-the-loop required for high-value deals or first negotiations with a supplier.
- Prefer AASM (or equivalent) for Negotiation status transitions.
- Full conversation + tool call history must be persisted for audit.
- Full design reference: docs/negotiation-agent-architecture.md
- Do not break existing invoice management. Prefer small, focused changes.
