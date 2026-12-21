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