# Riverbend data trust report

**"Now":** 1 December 2026 00:00 (data cut-off)
**Status:** Task 2 (profiling) complete. Tasks 3–4 (keys, duplicates, reconciliation) to follow.

## Confirmed findings

| # | Finding | Table | Rows affected | Query | Business impact |
| --- | --- | --- | --- | --- | --- |
| F1 | Latest carrier export is from 25 Nov 02:15, about 6 days old; shipments created after it are missing from the export (last run 19,350 rows vs 20,000 shipments) | carrier_export | Whole export | 01_profile.sql §2 | Any answer using carrier data is 6 days out of date |
| F2 | Customers with no email | customers | 52 | 01_profile.sql §3 | AI assistant cannot reply to these customers |
| F3 | Region values inconsistent: 46 exact values (29 after trim and lower case) against about 12 real regions. Trailing spaces, case (LONDON, wales), abbreviations (N East, NI, Yorks), alternative names (Greater London, The Midlands). Case variants were hidden by the case-insensitive collation | shipments, customers | Hundreds of rows | 01_profile.sql §4 | Regional reports and AI answers by region are wrong |
| F4 | Delivered date earlier than created date | shipments | 31 | 01_profile.sql §6a | Impossible dates; delivery-time metrics wrong |
| F5 | Status DELIVERED but no delivered date. Cross-check: 1,899 null delivered dates − 1,835 legitimately undelivered (FAILED 812 + RETURNED 763 + IN_TRANSIT 211 + CREATED 49) = 64 | shipments | 64 | 01_profile.sql §1a, §6b | On-time and late-delivery rates cannot be calculated for these |

## Checked and clean

- Money values (parcel_value, amount): no nulls, zeros or negatives
- No shipment promised before it was created (§6d)
- No tracking events on or after the cut-off (§6e)
- No nulls in shipments' customer_id, region, parcel_value or status
- promised_date up to 3 Dec is legitimate (promises run into the future)

## Open questions (for Tasks 3–4)

- customers has 2,037 rows against about 2,000 expected. Are there duplicate people?
- Orphans: do all shipments, events, exceptions and payments link to a real parent?
- Can one exception have more than one payment? Is any payment repeated?
- Do delivery dates in carrier_export agree with shipments?