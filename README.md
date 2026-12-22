# Riverbend Logistics: delivery data trust for an AI assistant

A hands-on Forward Deployed Engineer lab: before an AI assistant drafts replies to customers about late or failed deliveries, can the delivery data be trusted? MySQL 8, synthetic data with planted defects.

## The questions
1. Can Riverbend trust its delivery data enough to put an AI on top of it?
2. Which delivery problems cost most, and where?
3. What does a safe data interface for the assistant look like?

## Approach
1. **Profile** every table: dates, freshness, nulls, categories, ranges, logic
2. **Prove keys**, find orphans and duplicates, show and fix join fan-out
3. **Reconcile** against the carrier's export, separating stale data from real conflicts, with a third source (delivery scans) as tie-breaker
4. **Answer business questions** with rates, not counts; window functions for trends, streaks and running totals
5. **Build trusted views**, with grain and reconciliation checks
6. **Change data safely** (preview, backup, transaction, verify) and justify an index with EXPLAIN
7. **AI-safe interface:** masked view, read-only login, audit log, eval set

## Key findings
- 10 data problems found (9½ of 10 planted defects, plus extras), including £1,165.37 in duplicate compensation and 143 wrong carrier delivery dates
- Damaged and lost parcels = 96% of compensation; North East worst for damage per shipment, Northern Ireland for lateness
- A likely network-wide late week (14–20 September) found by combining a 7-day moving average with a gaps-and-islands analysis

## Repository
- `sql/01_schema`: schema and grain of every table
- `sql/02_profiling`: profiling, keys and orphans, reconciliation
- `sql/03_analysis`: business questions, window functions, region mapping
- `sql/04_views`: trusted views and the AI-safe view
- `sql/05_changes`: safe change and indexing evidence
- `docs/`: data trust report, CTO update, handover pack
- `scripts/seed.py`: reproducible data generator; `answers/`: the planted-defects answer key

## Run it
1. `python -m pip install PyMySQL`
2. Create `.env` with MYSQL_HOST, MYSQL_USER, MYSQL_PASSWORD
3. Run `sql/01_schema/schema.sql`, then `python scripts/seed.py`

## What I'd do next
Recover the 31 impossible dates from scans; extend is_late to overdue parcels; normalised customer matching; automated daily checks; connect a model and score it against the eval set.