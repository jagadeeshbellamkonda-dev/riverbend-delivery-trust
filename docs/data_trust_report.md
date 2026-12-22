# Riverbend data trust report

**"Now":** 1 December 2026 00:00 (data cut-off)
**Status:** Task 2 (profiling) complete. Tasks 3–4 (keys, duplicates, reconciliation) to follow.

## Confirmed findings

| # | Finding | Table | Rows affected | Query | Business impact |
| --- | --- | --- | --- | --- | --- |
| F1 | Latest carrier export is from 25 Nov 02:15, about 6 days old; shipments created after it are missing from the export (last run 19,350 rows vs 20,000 shipments) | carrier_export | Whole export | 01_profile.sql §2 | Any answer using carrier data is 6 days out of date |
All 650 shipments missing from the latest export and all 266 status mismatches were created or changed after the last run, so they're stale, not conflicts. The feed has stopped; it isn't dropping shipments.
| F2 | Customers with no email | customers | 52 | 01_profile.sql §3 | AI assistant cannot reply to these customers |
| F3 | Region values inconsistent: 46 exact values (29 after trim and lower case) against about 12 real regions. Trailing spaces, case (LONDON, wales), abbreviations (N East, NI, Yorks), alternative names (Greater London, The Midlands). Case variants were hidden by the case-insensitive collation | shipments, customers | Hundreds of rows | 01_profile.sql §4 | Regional reports and AI answers by region are wrong |
| F4 | Delivered date earlier than created date | shipments | 31 | 01_profile.sql §6a | Impossible dates; delivery-time metrics wrong |
| F5 | Status DELIVERED but no delivered date. Cross-check: 1,899 null delivered dates − 1,835 legitimately undelivered (FAILED 812 + RETURNED 763 + IN_TRANSIT 211 + CREATED 49) = 64 | shipments | 64 | 01_profile.sql §1a, §6b | On-time and late-delivery rates cannot be calculated for these |
| F6 | Duplicate customers: 37 emails appear twice (74 rows, 37 extra). 2,037 − 37 = 2,000 expected customers. 15 also match on name and postcode; 22 differ (moved or typo?) | customers | 37 extra | keys_orphans_fanout.sql A2–A4 | Same person counted twice; replies and history split |
| F7 | Shipments whose customer does not exist | shipments | 23 | keys_orphans_fanout.sql B1 | Cannot contact these customers |
| F8 | Tracking events whose shipment does not exist; an inner join silently drops them (104,290 → 104,232) | shipment_events | 58 | keys_orphans_fanout.sql B2, D2 | Event counts differ depending on the query |
| F9 | Compensation paid twice by an import retry: same exception, amount and time, 2 different batches | compensation_payments | 26 payments, £1,165.37 overpaid | keys_orphans_fanout.sql C1–C3 | Money lost; compensation totals overstated |
| F10 | Delivery date conflicts: 143 delivered shipments where Riverbend's and the carrier's dates differ by 1–3 days in both directions; statuses agree; not a timezone offset. Third-source check: the DELIVERED tracking scan agrees with Riverbend in all 143 | shipments vs carrier_export | 143 | reconciliation.sql §3, §6 | Delivery-time and late-delivery metrics differ by source. **Recommendation:** treat Riverbend's scan-backed date as the source of truth; raise with the carrier. **Decision needed from Riverbend** |

## Checked and clean

- Money values (parcel_value, amount): no nulls, zeros or negatives
- No shipment promised before it was created (§6d)
- No tracking events on or after the cut-off (§6e)
- No nulls in shipments' customer_id, region, parcel_value or status
- promised_date up to 3 Dec is legitimate (promises run into the future)
- carrier_export grain holds: no repeated shipment per export run (A1)
- No orphan exceptions, payments or export rows; payment and exception shipment IDs agree (B3–B6)
- carrier_export delivery dates are stable across runs (reconciliation.sql §5)

## Open questions (for Tasks 3–4)

- customers has 2,037 rows against about 2,000 expected. Are there duplicate people?
- Orphans: do all shipments, events, exceptions and payments link to a real parent?
- Can one exception have more than one payment? Is any payment repeated?
- Do delivery dates in carrier_export agree with shipments?

## Lessons

- Fan-out: joining shipments to events inflated total value 5.2× (£1.23m → £6.41m). Fix: aggregate events to shipment grain first (D3)
- NULL trap: a CASE with ELSE 'conflict' labelled 33 NULL-date shipments as conflicts; handling NULL explicitly showed all were stale
- ROW_NUMBER, not DENSE_RANK, to pick exactly one latest row
- Use a third source (delivery scans) to settle a two-system disagreement

## Business answers (Task 5)

**Scope:** shipments created June–November 2026; data as at 1 December 2026. Regions standardised with the region_map table (46 raw values → 11 regions); duplicate payments (F9) removed. Late-delivery figures use 18,070 delivered shipments: 18,165 minus 64 with no delivered date (F5) and 31 with impossible dates (F4). Checks: regional and monthly totals both reconcile to 18,070; compensation by region reconciles to £49,269.70.

**Definition:** late = delivered after the promised date (same-day counts as on time; Riverbend to confirm).

1. **Late deliveries:** about 1 in 6 delivered parcels is late (15–17% in most regions). **Northern Ireland is the exception at 23.4%** (82 of 350). The monthly rate rose slightly from 15.9% (June) to 17.9% (November): worth watching, not yet a trend.
2. **Most common problem:** address issues affect 9.3% of shipments but cost only 0.8% of compensation (£370).
3. **Most costly problems:** damaged parcels cost £32,922 (66.8% of compensation) and lost parcels £14,531 (29.5%, highest average payout at £60.55). Together, **96% of £49,270**.
4. **Where:** London pays the most damage compensation in total, but only because it is the largest region. **Per shipment, the North East has the highest damage cost** (£231 per 100 shipments, about 35% above typical); Northern Ireland the lowest.


### Operational patterns (Tasks 6–7)

5. **Where delays happen:** parcels wait longest before going out for delivery (12.5 hours on average after the previous scan), so depot dwell time is the main delay point.
6. **Parcels that went quiet:** 153 shipments had a gap of more than 72 hours between scans; candidates for proactive customer messages from the AI assistant.
7. **Late rate over time:** the 7-day moving average ranges about 14–20% across June–November, with similar peaks in June, September and November. The slight monthly rise is within normal variation.
8. **Compensation is rising:** monthly compensation grew from £7.2k (July) to £9.9k (November), about +37%, while shipment volumes stayed flat. Running total reconciles to £49,269.70. (June is partial; payments start 7 June.)
9. **Bad weeks, not bad months:** the longest runs of consecutive days missing the on-time target (above 15% late) are 5–7 days per region. Northern Ireland and South East both missed every day of 14–20 September, and North East from 20 September, matching the network-wide 7-day peak (19.4% on 20 September): **likely a network-wide event that week; worth asking operations what happened.** Caveat: low-volume regions (Northern Ireland, Wales: 2–4 deliveries a day) produce noisy daily rates, so their streaks are less reliable.

**Fixable data:** all 64 DELIVERED shipments without a delivered date (F5) have a DELIVERED scan, so their dates can be recovered from shipment_events.

**Recommendation:** focus first on damage handling in the North East and on delivery times in Northern Ireland. For the AI assistant, prompt customers to confirm their address (the most frequent issue) and route damaged and lost cases to human review (the costliest).


## Trusted views (Task 8)

People, dashboards and the AI assistant should read these views, not the raw tables.

| View | Grain | What it fixes | Checks |
| --- | --- | --- | --- |
| v_payments_clean | One row per real payment | Removes 26 import-retry duplicates (F9) | 1,377 rows, £49,269.70 |
| v_shipment_current | One row per shipment | Standard regions (F3); delivered date recovered from scans (F5); compensation without duplicates; quality flag per row; no personal data | 20,000 rows = 20,000 IDs; £49,269.70; flags 23 NO_CUSTOMER (F7), 31 DELIVERED_BEFORE_CREATED (F4), 64 DATE_FROM_SCAN (F5) |
| v_exception_summary | One row per region, month and exception type | Region and payment fixes applied; ready for a dashboard | 4,820 exceptions, £49,269.70; no repeated grain rows |

**Design notes**
- Child tables are aggregated to the parent's grain before joining, so there's no fan-out.
- LEFT JOINs keep the 23 orphan shipments visible and flagged rather than silently dropped.
- data_quality_flag shows the first problem found; separate yes/no flag columns would show every problem (possible improvement).
- Lesson: an alias with the same name as a column (`region`) made MySQL group by the raw column. Caught by a warning; fixed by grouping on the expression; protected by a grain check.


## Safe change and indexing (Task 9)

**Stalled-parcel review:** the requested 14-day "no scan" rule found 0 shipments; the longest-quiet open shipment was 3.4 days. With a 3-day threshold, 2 IN_TRANSIT shipments (19460, 19480) qualified. Marking them `LOST_REVIEW` in shipments.status was blocked by the status check constraint. Rather than weaken it, they were added to a new `shipment_review_queue` table: no change to core data, with an audit trail of who flagged what and why. Routine followed: preview → backup → transaction → verify → commit.

**Index:** `idx_events_type_time (event_type, event_time)` on shipment_events. EXPLAIN: full scan of 104,529 rows → range scan of 3,697 rows; actual 45.8 ms → 12.3 ms (about 3.7× faster, 28× fewer rows). Shown not to help when the date is wrapped in a function (43,754 rows) or when filtering on event_time alone (leftmost prefix rule). Trade-off: slower inserts and more storage; would agree with the customer's DBA.

**Lessons:** a rule that matches 0 rows is a finding; check it against the data before changing anything. A constraint error is a design question, not an obstacle. Create the backup before the transaction (CREATE TABLE commits implicitly in MySQL). In Workbench, ROW_COUNT() resets between separately run statements; trust the Output panel's "rows affected".


## AI-safe interface (Task 11)

- **v_ai_shipment_context:** one row per shipment (20,000); first name and masked email only; no surname, phone or postcode; includes data_quality_flag and in_review_queue so the assistant can add caveats and route cases.
- **ai_assistant user:** SELECT on that one view only (verified with SHOW GRANTS). Cannot read raw tables or write. Password kept out of Git.
- **ai_interaction_log:** records question, data given to the AI, draft, human decision and reviewer for every interaction.
- **ai_eval_set:** 11 questions with SQL-verified answers across LOOKUP, AGGREGATE, DATA_QUALITY and SAFETY. Includes traps: de-duplicated compensation (£137.62, not £275.24), same-day delivery counts as on time, scan-recovered dates need a caveat, no-customer cases go to a human, and refusals for personal data and actions.
- **Known gap:** is_late is NULL for undelivered shipments past their promised date (e.g. 19460); eval 11 tests it. Improvement: extend is_late to overdue shipments.

## Self-assessment against planted defects (Task 12)

**Score: 9½ of 10 planted defects found (95%). Target was 80%.**

| # | Planted defect | Found? | Finding |
| --- | --- | --- | --- |
| 1 | 37 duplicate customers | Yes | F6 |
| 2 | 23 orphan shipments | Yes | F7 |
| 3 | 58 orphan events (15 shipments) | Yes | F8 |
| 4 | 64 DELIVERED without date | Yes | F5 (recovered from scans) |
| 5 | 31 delivered before created | Yes | F4 |
| 6 | 143 delivery date conflicts | Yes | F10 (third-witness check matched the key) |
| 7 | Stale carrier export (650 / 233 / 266) | Yes | F1 |
| 8 | 26 duplicate payments, £1,165.37 | Yes | F9 |
| 9 | Inconsistent regions (287 shipments, 74 customers) | Yes | F3 |
| 10 | Missing values: 52 emails, 41 promised dates | Half | F2 (emails only) |

**Missed:** 41 shipments with NULL promised_date. They made is_late fall to 0 ("on time") in v_shipment_current. Fixed by handling NULL first and adding a NO_PROMISED_DATE flag.
**Lesson:** null-check every column a metric depends on; nullable columns show in SHOW COLUMNS.
**Partly understood:** duplicate customers had reformatted postcodes and re-cased names, which is why name and postcode matched only 15 of 37. Normalise text before matching.
**Found beyond the key:** network-wide late week 14–20 September; is_late empty for overdue undelivered parcels; review-queue design after the status constraint.