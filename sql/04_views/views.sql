USE riverbend;

-- =========================================================
-- VIEW 1: v_payments_clean
-- Grain: one row per real compensation payment (import-retry duplicates removed, F9)
-- =========================================================
CREATE OR REPLACE VIEW v_payments_clean AS
SELECT payment_id, shipment_id, exception_id, amount, paid_at, import_batch_id
FROM (
  SELECT p.*,
         ROW_NUMBER() OVER (PARTITION BY exception_id, amount, paid_at ORDER BY payment_id) AS rn
  FROM compensation_payments p
) t
-- HINT: keep the first copy only
WHERE rn = 1;

-- CHECK: 1,377 rows and £49,269.70
SELECT COUNT(*), SUM(amount) FROM v_payments_clean;


-- =========================================================
-- VIEW 2: v_shipment_current
-- Grain: one row per shipment (20,000 rows)
-- Purpose: the single trusted picture of each shipment, for people and the AI assistant
-- Definitions:
--   region            = standard region via region_map (F3)
--   delivered_date    = shipments.delivered_date, or the DELIVERED scan date when missing (F5)
--   is_late           = delivered after the promised date (same day = on time)
--   compensation_gbp  = total from v_payments_clean (duplicates removed)
--   data_quality_flag = why a row should not be trusted automatically
-- No customer personal data (name, email, phone, postcode) in this view.
-- =========================================================
CREATE OR REPLACE VIEW v_shipment_current AS
WITH latest_scan AS (
  SELECT shipment_id, event_type AS latest_scan_type, event_time AS latest_scan_time
  FROM (
    SELECT e.*, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY event_time DESC, event_id DESC) AS rn
    FROM shipment_events e
  ) t
  WHERE rn = 1
),
delivered_scan AS (
  SELECT shipment_id, DATE(MAX(event_time)) AS scan_delivered_date
  FROM shipment_events
  WHERE event_type = 'DELIVERED'
  GROUP BY shipment_id
),
exc AS (   -- aggregate to shipment grain BEFORE joining (no fan-out)
  SELECT shipment_id, COUNT(*) AS exception_count
  FROM delivery_exceptions
  GROUP BY shipment_id
),
pay AS (
  SELECT shipment_id, SUM(amount) AS compensation_gbp
  FROM v_payments_clean
  GROUP BY shipment_id
)
SELECT s.shipment_id,
       s.customer_id,
       m.region_std AS region,
       s.service_level,
       s.status,
       s.created_at,
       s.promised_date,
       -- HINT: function that returns the first non-null value
       coalesce(s.delivered_date, ds.scan_delivered_date) AS delivered_date,
       ls.latest_scan_type,
       ls.latest_scan_time,
       COALESCE(exc.exception_count, 0) AS exception_count,
       COALESCE(pay.compensation_gbp, 0) AS compensation_gbp,
       CASE WHEN s.status <> 'DELIVERED' THEN NULL
            WHEN COALESCE(s.delivered_date, ds.scan_delivered_date) > s.promised_date THEN 1
            ELSE 0 END AS is_late,
       CASE WHEN c.customer_id IS NULL                       THEN 'NO_CUSTOMER'
            WHEN s.delivered_date < DATE(s.created_at)       THEN 'DELIVERED_BEFORE_CREATED'
            WHEN s.status = 'DELIVERED' AND s.delivered_date IS NULL THEN 'DATE_FROM_SCAN'
            ELSE 'OK' END AS data_quality_flag
FROM shipments s
JOIN region_map m          ON m.region_raw = LOWER(TRIM(s.region))
LEFT JOIN customers c      ON c.customer_id = s.customer_id
LEFT JOIN latest_scan ls   ON ls.shipment_id = s.shipment_id
LEFT JOIN delivered_scan ds ON ds.shipment_id = s.shipment_id
LEFT JOIN exc              ON exc.shipment_id = s.shipment_id
LEFT JOIN pay              ON pay.shipment_id = s.shipment_id;

-- CHECK 1: grain. Must be 20,000 rows and 20,000 distinct shipment_ids
SELECT COUNT(*), COUNT(DISTINCT shipment_id) FROM v_shipment_current;

-- CHECK 2: compensation reconciles. Must be £49,269.70
SELECT SUM(compensation_gbp) FROM v_shipment_current;

-- CHECK 3: quality flags. Compare with your findings F4, F5, F7
-- HINT: the column you are counting by
SELECT data_quality_flag, COUNT(*) FROM v_shipment_current GROUP BY data_quality_flag;

-- CHECK 4: no personal data. List the view's columns
SHOW COLUMNS FROM v_shipment_current;


-- =========================================================
-- VIEW 3: v_exception_summary
-- Grain: one row per region per month per exception type
-- Purpose: the "what costs us most, and where" answer, ready for a dashboard
-- =========================================================
CREATE OR REPLACE VIEW v_exception_summary AS
WITH exc_pay AS (   -- payments to exception grain first
  SELECT exception_id, SUM(amount) AS paid_gbp
  FROM v_payments_clean
  GROUP BY exception_id
)
SELECT m.region_std AS region,
       DATE_FORMAT(x.reported_at, '%Y-%m') AS month,
       x.exception_type,
       COUNT(*) AS exceptions,
       COALESCE(SUM(ep.paid_gbp), 0) AS paid_gbp
FROM delivery_exceptions x
JOIN shipments s     ON s.shipment_id = x.shipment_id
JOIN region_map m    ON m.region_raw = LOWER(TRIM(s.region))
LEFT JOIN exc_pay ep ON ep.exception_id = x.exception_id
-- HINT: the three non-aggregated columns
-- GROUP BY region, month, exception_type;
GROUP BY m.region_std, DATE_FORMAT(x.reported_at, '%Y-%m'), x.exception_type;

-- CHECK: 4,820 exceptions and £49,269.70 in total
SELECT SUM(exceptions), SUM(paid_gbp) FROM v_exception_summary;