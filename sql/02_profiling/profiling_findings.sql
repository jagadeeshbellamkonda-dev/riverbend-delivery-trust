USE riverbend;
-- "Now" = 2026-12-01 00:00

-- =========================================================
-- 1. DATE RANGES
-- =========================================================

-- 1a. shipments: four date columns
-- HINT: which function counts nulls in one pass? (same as the customers query)
SELECT MIN(created_at), MAX(created_at),
       MIN(promised_date), MAX(promised_date),
       MIN(delivered_date), MAX(delivered_date),
       SUM(delivered_date is NULL) AS null_delivered
FROM shipments;

-- 1b. shipment_events
-- HINT: the timestamp column of a tracking scan
SELECT MIN(event_time), MAX(event_time), COUNT(*) FROM shipment_events;

-- 1c. delivery_exceptions
SELECT MIN(reported_at), MAX(reported_at), SUM(reported_at IS NULL) AS null_reported
FROM delivery_exceptions;

-- 1d. compensation_payments
-- HINT: aggregate that returns the latest value
SELECT MIN(paid_at), max(paid_at), SUM(paid_at IS NULL) AS null_paid
FROM compensation_payments;

-- 1e. carrier_export
SELECT MIN(loaded_at), MAX(loaded_at),
       MIN(carrier_delivered_date), MAX(carrier_delivered_date)
FROM carrier_export;

-- =========================================================
-- 2. FRESHNESS: how old is the newest export?
-- =========================================================
-- HINT: MySQL function giving the difference in days between two dates
SELECT MAX(loaded_at) AS latest_export,
       datediff('2026-12-01', MAX(loaded_at)) AS days_old
FROM carrier_export;

-- 2b. rows per export run: does every run look complete?
-- HINT: group by the column that identifies a run
SELECT loaded_at, COUNT(*) AS rows_in_run
FROM carrier_export
GROUP BY loaded_at
ORDER BY loaded_at;

-- =========================================================
-- 3. NULLS in important columns
-- =========================================================
-- HINT: count nulls in customer_id
SELECT SUM(customer_id IS NULL) AS null_customer,
       SUM(region IS NULL) AS null_region,
       SUM(parcel_value IS NULL) AS null_value,
       SUM(status IS NULL) AS null_status
FROM shipments;


-- HINT: the contact column most likely to be missing
SELECT SUM(email IS NULL) AS null_email,
       SUM(postcode IS NULL) AS null_postcode,
       SUM(region IS NULL) AS null_region
FROM customers;

SELECT SUM(amount IS NULL) AS null_amount,
       SUM(exception_id IS NULL) AS null_exception,
       SUM(import_batch_id IS NULL) AS null_batch
FROM compensation_payments;

-- =========================================================
-- 4. CATEGORIES: look closely at spelling and case
-- =========================================================
-- HINT: the column you are grouping on
SELECT region, COUNT(*) FROM shipments GROUP BY region ORDER BY region;

SELECT region, COUNT(*) FROM customers GROUP BY region ORDER BY region;

SELECT status, COUNT(*) FROM shipments GROUP BY status ORDER BY 2 desc;   -- HINT: largest first

SELECT service_level, COUNT(*) FROM shipments GROUP BY service_level;

SELECT event_type, COUNT(*) FROM shipment_events GROUP BY event_type ORDER BY 2 DESC;

SELECT exception_type, COUNT(*) FROM delivery_exceptions GROUP BY exception_type ORDER BY 2 DESC;

SELECT carrier_status, COUNT(*) FROM carrier_export GROUP BY carrier_status ORDER BY 2 DESC;


-- Extra: exact-text check (finds trailing spaces and case variants)
-- HINT: function that returns the length of a string
SELECT region, length(region) AS len, COUNT(*)
FROM shipments GROUP BY region, len ORDER BY region;

-- =========================================================
-- 5. RANGES: money and values
-- =========================================================
-- HINT: count rows where the value is zero or below
SELECT MIN(parcel_value), MAX(parcel_value), AVG(parcel_value),
       SUM(parcel_value <= 0) AS zero_or_negative
FROM shipments;

SELECT MIN(amount), MAX(amount), AVG(amount),
       SUM(amount <= 0) AS zero_or_negative
FROM compensation_payments;

-- =========================================================
-- 6. LOGIC: dates in the wrong order (should return 0 rows)
-- =========================================================
-- 6a. delivered before created
-- HINT: comparison operator
SELECT COUNT(*) AS delivered_before_created
FROM shipments
WHERE delivered_date < DATE(created_at);


-- 6b. status says DELIVERED but no delivered date
SELECT COUNT(*) AS delivered_without_date
FROM shipments
WHERE status = 'DELIVERED' AND delivered_date IS null;

-- 6c. has a delivered date but status is not DELIVERED
SELECT status, COUNT(*)
FROM shipments
WHERE delivered_date IS NOT NULL AND status <> 'DELIVERED'
GROUP BY status;

-- 6d. promised before created
SELECT COUNT(*) AS promised_before_created
FROM shipments
WHERE promised_date < DATE(created_at);

-- 6e. anything dated after "now"
SELECT COUNT(*) AS future_events
FROM shipment_events
WHERE event_time >= '2026-12-01';

-- Region values with exact, case-sensitive matching
-- (utf8mb4_bin compares the raw characters, so 'wales' and 'Wales' stay separate)
SELECT region COLLATE utf8mb4_bin AS region_exact,
       LENGTH(region) AS len,
       COUNT(*) AS shipments
FROM shipments
GROUP BY region_exact, len
ORDER BY region_exact;

SELECT region COLLATE utf8mb4_bin AS region_exact,
       LENGTH(region) AS len,
       COUNT(*) AS customers
FROM customers
GROUP BY region_exact, len
ORDER BY region_exact;

SELECT COUNT(DISTINCT region COLLATE utf8mb4_bin)       AS exact_values,
       COUNT(DISTINCT LOWER(TRIM(region)))              AS after_trim_and_lower
FROM shipments;