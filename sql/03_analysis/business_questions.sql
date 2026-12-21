USE riverbend;
-- "Now" = 2026-12-01 00:00. Latest export run = 2026-11-25 02:15

-- =========================================================
-- 1. PICK EACH SHIPMENT'S LATEST EXPORT ROW
-- =========================================================
-- HINT: the window function that numbers rows 1, 2, 3 with no ties
WITH latest AS (
  SELECT ce.*,
         dense_rank() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
)
SELECT COUNT(*) AS shipments_in_export
FROM latest
WHERE rn = 1;
-- Compare with 20,000 shipments. How many are missing from the export?

-- =========================================================
-- 2. COVERAGE: which shipments are missing from the export, and why?
-- =========================================================
-- HINT: the export run time; anything created after it could not be in it
WITH latest AS (
  SELECT ce.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
)
SELECT CASE WHEN s.created_at >= (SELECT MAX(loaded_at) FROM carrier_export) THEN 'created after last export (stale)'
            ELSE 'should be in export (missing)' END AS reason,
       COUNT(*) AS shipments
FROM shipments s
LEFT JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
WHERE l.shipment_id IS NULL
GROUP BY reason;

-- =========================================================
-- 3. DELIVERY DATE CONFLICTS (both systems have a date, and they differ)
-- =========================================================
-- HINT: "not equal"
WITH latest AS (
  SELECT ce.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
)
SELECT COUNT(*) AS date_conflicts
FROM shipments s
JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
WHERE s.delivered_date IS NOT NULL
  AND l.carrier_delivered_date IS NOT NULL
  AND s.delivered_date <> l.carrier_delivered_date;
  

-- 3b. How big are the differences? (a few days, or weeks?)
-- HINT: MySQL function for the difference in days
WITH latest AS (
  SELECT ce.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
)
SELECT datediff(s.delivered_date, l.carrier_delivered_date) AS days_diff,
       COUNT(*) AS shipments
FROM shipments s
JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
WHERE s.delivered_date <> l.carrier_delivered_date
GROUP BY days_diff
ORDER BY days_diff;

-- 3c. Look at 10 examples
WITH latest AS (
  SELECT ce.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
)
SELECT s.shipment_id, s.status, s.delivered_date,
       l.carrier_status, l.carrier_delivered_date, l.loaded_at
FROM shipments s
JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
WHERE s.delivered_date <> l.carrier_delivered_date
LIMIT 10;

-- =========================================================
-- 4. STATUS MISMATCHES: stale or real conflict?
-- =========================================================
-- If Riverbend's delivery happened AFTER the last export, the carrier simply hasn't seen it yet (stale).
-- If it happened BEFORE the last export, the systems genuinely disagree (conflict).
-- HINT: compare the delivered date with the export date
WITH latest AS (
  SELECT ce.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
)
SELECT s.status AS riverbend_status, l.carrier_status,
       CASE WHEN s.delivered_date >= DATE(l.loaded_at) THEN 'stale' ELSE 'conflict' END AS kind,
       COUNT(*) AS shipments
FROM shipments s
JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
WHERE s.status <> l.carrier_status
GROUP BY riverbend_status, carrier_status, kind
ORDER BY shipments DESC;


-- =========================================================
-- 5. DOES THE CARRIER CHANGE ITS OWN ANSWER BETWEEN RUNS?
-- =========================================================
-- HINT: count the distinct delivered dates one shipment has across runs
SELECT COUNT(*) AS shipments_with_changing_dates
FROM (
  SELECT shipment_id
  FROM carrier_export
  WHERE carrier_delivered_date IS NOT NULL
  GROUP BY shipment_id
  HAVING COUNT(DISTINCT carrier_delivered_date) > 1
) t;


WITH latest AS (
  SELECT ce.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
),
last_event AS (
  -- HINT: the aggregate that gives the most recent time
  SELECT shipment_id, max(event_time) AS last_event_time
  FROM shipment_events
  GROUP BY shipment_id
)
SELECT s.status AS riverbend_status, l.carrier_status,
       CASE WHEN le.last_event_time IS NULL THEN 'no events'
            WHEN le.last_event_time >= l.loaded_at THEN 'stale'
            ELSE 'conflict' END AS kind,
       COUNT(*) AS shipments
FROM shipments s
JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
LEFT JOIN last_event le ON le.shipment_id = s.shipment_id
WHERE s.status <> l.carrier_status
GROUP BY riverbend_status, carrier_status, kind
ORDER BY shipments DESC;

-- =========================================================
-- 6. THIRD WITNESS: which system do the delivery scans agree with?
-- =========================================================
WITH latest AS (
  SELECT ce.*,
         ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY loaded_at DESC) AS rn
  FROM carrier_export ce
),
scan AS (
  SELECT shipment_id, DATE(MAX(event_time)) AS scan_date
  FROM shipment_events
  WHERE event_type = 'DELIVERED'
  GROUP BY shipment_id
)
SELECT CASE WHEN sc.scan_date IS NULL                    THEN 'no delivery scan'
            WHEN sc.scan_date = s.delivered_date         THEN 'scan agrees with Riverbend'
            WHEN sc.scan_date = l.carrier_delivered_date THEN 'scan agrees with carrier'
            ELSE 'scan agrees with neither' END AS verdict,
       COUNT(*) AS shipments
FROM shipments s
JOIN latest l ON l.shipment_id = s.shipment_id AND l.rn = 1
LEFT JOIN scan sc ON sc.shipment_id = s.shipment_id
WHERE s.delivered_date <> l.carrier_delivered_date
GROUP BY verdict;



USE riverbend;

-- Region mapping: messy value (trimmed, lower case) -> standard region
-- Decision recorded: Greater London -> London, East Anglia -> East of England,
-- The Midlands -> Midlands. Riverbend to confirm.
CREATE TABLE region_map (
  region_raw VARCHAR(50) PRIMARY KEY,
  region_std VARCHAR(50) NOT NULL
);

INSERT INTO region_map (region_raw, region_std) VALUES
('london','London'), ('greater london','London'),
('east of england','East of England'), ('east anglia','East of England'),
('midlands','Midlands'), ('the midlands','Midlands'),
('north east','North East'), ('n east','North East'), ('north-east','North East'), ('northeast','North East'),
('north west','North West'), ('n west','North West'), ('north-west','North West'), ('northwest','North West'),
('south east','South East'), ('s east','South East'), ('south-east','South East'), ('southeast','South East'),
('south west','South West'), ('s west','South West'), ('south-west','South West'), ('southwest','South West'),
('northern ireland','Northern Ireland'), ('n ireland','Northern Ireland'), ('ni','Northern Ireland'),
('scotland','Scotland'), ('wales','Wales'),
('yorkshire','Yorkshire'), ('yorks','Yorkshire');

-- CHECK: every shipment region must map. Should return 0 rows.
-- HINT: the two functions that remove spaces and case
SELECT DISTINCT s.region
FROM shipments s
LEFT JOIN region_map m ON m.region_raw = lower(trim(s.region))
WHERE m.region_raw IS NULL;


USE riverbend;

-- =========================================================
-- Q1. LATE-DELIVERY RATE by region (and then by month)
-- Clean scope: DELIVERED, has a delivered date, not delivered before created
-- Late = delivered after the promised date
-- =========================================================
WITH clean_delivered AS (
  SELECT s.shipment_id, m.region_std, s.created_at, s.promised_date, s.delivered_date
  FROM shipments s
  JOIN region_map m ON m.region_raw = LOWER(TRIM(s.region))
  WHERE s.status = 'DELIVERED'
    AND s.delivered_date IS NOT NULL
    AND s.delivered_date >= DATE(s.created_at)          -- excludes F4 (31 rows)
)
-- HINT: comparison that means "late"
SELECT region_std,
       COUNT(*) AS delivered,
       SUM(delivered_date > promised_date) AS late,
       ROUND(100 * AVG(delivered_date > promised_date), 1) AS late_rate_pct
FROM clean_delivered
GROUP BY region_std
ORDER BY late_rate_pct DESC;

-- Q1b. same, by month (use the month it was delivered)
-- HINT: format the date as year-month
WITH clean_delivered AS (
  SELECT s.shipment_id, m.region_std, s.promised_date, s.delivered_date
  FROM shipments s
  JOIN region_map m ON m.region_raw = LOWER(TRIM(s.region))
  WHERE s.status = 'DELIVERED' AND s.delivered_date IS NOT NULL
    AND s.delivered_date >= DATE(s.created_at)
)
SELECT date_format(delivered_date, '%Y-%m') AS month,
       COUNT(*) AS delivered,
       ROUND(100 * AVG(delivered_date > promised_date), 1) AS late_rate_pct
FROM clean_delivered
GROUP BY month
ORDER BY month;

SELECT COUNT(*) FROM region_map;   -- should be 29

-- =========================================================
-- Q2. EXCEPTION RATE by type (rates, not counts)
-- =========================================================
-- HINT: total shipments, as a scalar subquery
SELECT x.exception_type,
       COUNT(*) AS exceptions,
       COUNT(DISTINCT x.shipment_id) AS shipments_affected,
       ROUND(100 * COUNT(DISTINCT x.shipment_id) / (SELECT COUNT(*) FROM shipments), 2) AS pct_of_shipments
FROM delivery_exceptions x
GROUP BY x.exception_type
ORDER BY shipments_affected DESC;

-- =========================================================
-- Q3. COMPENSATION PAID by exception type (duplicates removed)
-- =========================================================
WITH payments_clean AS (
  SELECT p.*,
         ROW_NUMBER() OVER (PARTITION BY exception_id, amount, paid_at ORDER BY payment_id) AS rn
  FROM compensation_payments p
)
-- HINT: keep only the first copy of each payment
SELECT x.exception_type,
       COUNT(*) AS payments,
       SUM(pc.amount) AS total_paid_gbp,
       ROUND(AVG(pc.amount), 2) AS avg_paid_gbp,
       ROUND(100 * SUM(pc.amount) / SUM(SUM(pc.amount)) OVER (), 1) AS pct_of_total
FROM payments_clean pc
JOIN delivery_exceptions x ON x.exception_id = pc.exception_id
WHERE pc.rn = 1
GROUP BY x.exception_type
ORDER BY total_paid_gbp DESC;

-- =========================================================
-- Q4. WHERE does compensation cost most? (type x region)
-- =========================================================
WITH payments_clean AS (
  SELECT p.*,
         ROW_NUMBER() OVER (PARTITION BY exception_id, amount, paid_at ORDER BY payment_id) AS rn
  FROM compensation_payments p
)
-- HINT: the standard region column from the mapping table
SELECT m.region_std, x.exception_type, SUM(pc.amount) AS total_paid_gbp
FROM payments_clean pc
JOIN delivery_exceptions x ON x.exception_id = pc.exception_id
JOIN shipments s           ON s.shipment_id = x.shipment_id
JOIN region_map m          ON m.region_raw = LOWER(TRIM(s.region))
WHERE pc.rn = 1
GROUP BY m.region_std, x.exception_type
ORDER BY total_paid_gbp DESC
LIMIT 10;
-- check: does the grand total equal (all payments - £1,165.37 duplicates)?