---
name: run-qa
description: >
  Provision Document Manager QA data and run the full automated suite.
  Use when the user says "run QA", "run the QA", or /run-qa.
---

# Run QA

Work in the repository root. The human guide is README.md. Follow these steps in order.

1. If `google-chrome`, `google-chrome-stable`, `chromium`, or `chromium-browser` is missing, say so and stop. The browser tests need it.
2. Install gems when `bundle check` fails: `bundle install`.
3. Prepare the development database: `bin/rails db:prepare`.
4. Seed the QA accounts and rewrite `test_data/`: `bin/rails db:seed`.
5. Run the model and controller tests: `bin/rails test`.
6. Load the seed in the test environment: `env RAILS_ENV=test bin/rails db:seed:replant`.
7. Run every browser test: `bin/rails test:system`.

Wait for each command to finish. Give the test commands at least 10 minutes. Do not drop or reset the development database. Do not start `bin/dev`. Do not commit.

Stop if Chrome is missing or if gem install, database prepare, or seed fails. If `bin/rails test` fails, still run the seed check and `bin/rails test:system`, then report every failure. Quote the failing summary. A passing run is every command exiting 0. Include the seeded wallet lines and the test counts in the report.
