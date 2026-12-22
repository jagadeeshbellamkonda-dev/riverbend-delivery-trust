# Handover pack: Riverbend delivery data

## What exists
| Object | Type | Grain | Purpose |
| --- | --- | --- | --- |
| region_map | Table | One row per raw region spelling | Maps 46 spellings to 11 regions |
| v_payments_clean | View | One row per real payment | Removes import-retry duplicates |
| v_shipment_current | View | One row per shipment | Trusted picture of each shipment, with data_quality_flag |
| v_exception_summary | View | Region × month × exception type | Dashboard-ready cost view |
| v_ai_shipment_context | View | One row per shipment | The only data the AI may read (masked) |
| shipment_review_queue | Table | One row per flagged shipment | Parcels for human investigation |
| ai_interaction_log | Table | One row per AI interaction | Audit trail |
| ai_eval_set | Table | One row per test question | Scoring the AI before and after changes |
| idx_events_type_time | Index | | Speeds up event-type + date queries (45.8 ms → 12.3 ms) |

## Daily checks (each should return 0, or the expected number)
- New duplicate payments: `sql/02_profiling/keys_orphans_fanout.sql` C2
- New orphans: same file, B1–B6
- Unmapped regions: `sql/03_analysis/00_region_map.sql`, final check
- Carrier feed freshness: `MAX(loaded_at)` from carrier_export (alert if older than 1 day)
- View reconciliation: SUM(compensation_gbp) from v_shipment_current = SUM(amount) from v_payments_clean

## Runbook
- **A new region spelling appears:** add it to region_map; re-run the unmapped check.
- **The carrier feed is late:** the AI must say delivery status may be out of date; contact the carrier.
- **Adding a shipment to the review queue:** INSERT into shipment_review_queue with a reason and your name; set resolved_at when closed.
- **Changing data:** preview → backup → transaction → verify → commit; keep the undo script (see `sql/05_changes/01_lost_review.sql`).
- **Changing the AI's data:** edit v_ai_shipment_context only; re-run the eval set before and after.

## Metric definitions
- **Late:** delivered after promised_date (same day = on time). Unknown if promised_date is missing.
- **Late rate:** late ÷ delivered shipments with valid dates.
- **Compensation:** sum of payments after removing import-retry duplicates.

## Access
- `ai_assistant`: SELECT on v_ai_shipment_context only. Password held by Riverbend IT, not in code.

## Open decisions and known gaps
- Source of truth for delivery dates (recommend Riverbend's scan-backed date)
- Duplicate customers: 37 to merge; normalise postcode and name before matching
- Official region list (current mapping is our assumption: Greater London → London, East Anglia → East of England, The Midlands → Midlands)
- is_late is empty for undelivered parcels past their promised date (eval 11 tests this)
- The 31 impossible delivered dates could be recovered from scans, as was done for the 64 missing dates