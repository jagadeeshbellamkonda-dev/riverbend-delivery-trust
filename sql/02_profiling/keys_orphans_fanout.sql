USE riverbend;

-- =========================================================
-- A. IS THE GRAIN REALLY UNIQUE?
-- =========================================================

-- A1. carrier_export: grain is shipment + export run. Any repeats?
-- HINT: the clause that filters groups after GROUP BY
SELECT shipment_id, loaded_at, COUNT(*) AS n
FROM carrier_export
GROUP BY shipment_id, loaded_at
having count(*) > 1;

-- A2. customers: same real person under different customer_ids? (by email)
-- HINT: the function that removes leading and trailing spaces
SELECT LOWER(trim(email)) AS email_clean, COUNT(*) AS n
FROM customers
WHERE email IS NOT NULL
GROUP BY email_clean
HAVING COUNT(*) > 1
ORDER BY n DESC;

-- A3. customers: same name and postcode, different IDs?
-- HINT: the second column that identifies the same household
SELECT LOWER(TRIM(full_name)) AS name_clean, postcode, COUNT(*) AS n
FROM customers
GROUP BY name_clean, postcode
HAVING COUNT(*) > 1;

-- A4. size the duplicate problem
-- HINT: add up the n column
WITH dupes AS (
  SELECT LOWER(TRIM(email)) AS email_clean, COUNT(*) AS n
  FROM customers WHERE email IS NOT NULL
  GROUP BY email_clean HAVING COUNT(*) > 1
)
SELECT COUNT(*) AS duplicate_groups, sum(n) AS rows_involved FROM dupes;

-- =========================================================
-- B. ORPHANS: child rows whose parent doesn't exist
-- Pattern: LEFT JOIN to the parent, keep rows where the parent is NULL
-- =========================================================

-- B1. shipments with no matching customer
-- HINT: test the parent's key for NULL
SELECT COUNT(*) AS orphan_shipments
FROM shipments s
LEFT JOIN customers c ON c.customer_id = s.customer_id
WHERE c.customer_id IS null;

-- B2. events with no matching shipment
-- HINT: the join column on the events side
SELECT COUNT(*) AS orphan_events
FROM shipment_events e
LEFT JOIN shipments s ON s.shipment_id = e.shipment_id
WHERE s.shipment_id IS NULL;

-- B3. exceptions with no matching shipment
-- HINT: the parent table
SELECT COUNT(*) AS orphan_exceptions
FROM delivery_exceptions x
LEFT JOIN shipments s ON s.shipment_id = x.shipment_id
WHERE s.shipment_id IS NULL;

-- B4. payments with no matching exception
-- HINT: the join column on the payments side
SELECT COUNT(*) AS orphan_payments
FROM compensation_payments p
LEFT JOIN delivery_exceptions x ON x.exception_id = p.exception_id
WHERE x.exception_id IS NULL;

-- B5. payments whose shipment_id disagrees with their exception's shipment_id
-- HINT: "not equal" operator
SELECT COUNT(*) AS mismatched_payments
FROM compensation_payments p
JOIN delivery_exceptions x ON x.exception_id = p.exception_id
WHERE p.shipment_id <> x.shipment_id;

-- B6. export rows for shipments that don't exist
SELECT COUNT(*) AS orphan_export_rows
FROM carrier_export ce
LEFT JOIN shipments s ON s.shipment_id = ce.shipment_id
WHERE s.shipment_id IS null;

-- =========================================================
-- C. REPEATED PAYMENTS
-- =========================================================

-- C1. exceptions with more than one payment
-- HINT: the column you are grouping on
SELECT exception_id, COUNT(*) AS payments, SUM(amount) AS total_paid
FROM compensation_payments
GROUP BY exception_id
HAVING COUNT(*) > 1
ORDER BY payments DESC;

-- C2. true duplicates? Same exception, amount and time, different batch
-- HINT: count the distinct values of the batch column
SELECT exception_id, amount, paid_at,
       COUNT(*) AS n,
       COUNT(DISTINCT import_batch_id) AS batches
FROM compensation_payments
GROUP BY exception_id, amount, paid_at
HAVING COUNT(*) > 1;

-- C3. money paid out twice (impact in pounds)
-- HINT: the extra copies = total copies minus one
WITH dup AS (
  SELECT exception_id, amount, paid_at, COUNT(*) AS n
  FROM compensation_payments
  GROUP BY exception_id, amount, paid_at
  HAVING COUNT(*) > 1
)
SELECT COUNT(*) AS duplicated_payments,
       SUM(amount * (n - 1)) AS overpaid_gbp
FROM dup;

-- =========================================================
-- D. FAN-OUT: see it happen, then fix it
-- =========================================================

-- D1. the true total parcel value (one row per shipment)
SELECT COUNT(*) AS rows_, SUM(parcel_value) AS total_value FROM shipments;

-- D2. WRONG: join to events, then sum the parcel value
-- HINT: the events table
SELECT COUNT(*) AS rows_, SUM(s.parcel_value) AS total_value
FROM shipments s
JOIN shipment_events e ON e.shipment_id = s.shipment_id;

-- D3. RIGHT: aggregate events to shipment grain first, then join
-- HINT: the grain you are aggregating to
WITH ev AS (
  SELECT shipment_id, COUNT(*) AS events
  FROM shipment_events
  GROUP BY shipment_id
)
SELECT COUNT(*) AS rows_, SUM(s.parcel_value) AS total_value, SUM(ev.events) AS total_events
FROM shipments s
LEFT JOIN ev ON ev.shipment_id = s.shipment_id;