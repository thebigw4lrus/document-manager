# Technical requirements

## Stack
1. Use ruby on rails
2. Use Postgres for strong consistency. We are working with money, so this is important

## High Level Design constraints
1. It has to be written so we can scale it up. Do good isolation 
2. I see the wallet and transaction table as a potential new service with kafka as interface (Including the matching part)
3. I see document identification (including OCR) service that be extracted out in the future with kafka as interface

## Design and UX
1. Just make sure the UX is good and the design is simple yet beautiful
