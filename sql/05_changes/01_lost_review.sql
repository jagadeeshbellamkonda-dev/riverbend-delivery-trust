USE riverbend;
-- =====================================================================
-- CHANGE: flag stalled shipments for investigation
-- Requested by: Head of Operations (lab assumption)
-- Date: 2026-12-22   Author: Jagadeesh
-- "Now" = 2026-12-01 00:00 (data cut-off)
--
-- OUTCOME SUMMARY
-- 1. Original rule (no scan for 14 days, since 2026-11-17) matched 0 shipments.
--    The longest-quiet open shipment had been quiet for 3.4 days, so the rule didn't fit the data.
-- 2. Revised rule (no scan for 3 days, since 2026-11-28) approved (lab assumption):
--    2 IN_TRANSIT shipments qualified: 19460 and 19480.
-- 3. UPDATE shipments.status to 'LOST_REVIEW' was rejected by check constraint
--    ck_shipments_status (error 3819). Nothing was changed.
-- 4. Decision: keep the constraint. "Needs review" is a workflow task, not a parcel status.
--    Created shipment_review_queue and inserted the 2 shipments instead
--    (core data untouched, auditable, reversible).
-- 5. Backup kept: backup_lost_review_20261222 (2 rows).
--
-- NOTE: this script has already been run. It is kept as a record.
--       Re-running the CREATE TABLE statements will fail because the tables exist.
-- =====================================================================


-- =====================================================================
-- STEP 1. PREVIEW with the original 14-day rule (no data touched)
-- Result: 0 rows
-- =====================================================================
WITH last_activity AS (
  SELECT s.shipment_id, s.status,
         COALESCE(MAX(e.event_time), s.created_at) AS last_seen
  FROM shipments s
  LEFT JOIN shipment_events e ON e.shipment_id = s.shipment_id
  WHERE s.status IN ('CREATED', 'IN_TRANSIT')
  GROUP BY s.shipment_id, s.status, s.created_at
)
SELECT status, COUNT(*) AS would_change
FROM last_activity
WHERE last_seen < '2026-11-17'
GROUP BY status;


-- =====================================================================
-- STEP 2. CHECK THE RULE AGAINST THE DATA: how long have open shipments been quiet?
-- Result: IN_TRANSIT 211, oldest activity 2026-11-27 14:21, max 3.4 days quiet
--         CREATED     49, oldest activity 2026-11-28 00:59, max 3.0 days quiet
-- =====================================================================
WITH last_activity AS (
  SELECT s.shipment_id, s.status,
         COALESCE(MAX(e.event_time), s.created_at) AS last_seen
  FROM shipments s
  LEFT JOIN shipment_events e ON e.shipment_id = s.shipment_id
  WHERE s.status IN ('CREATED', 'IN_TRANSIT')
  GROUP BY s.shipment_id, s.status, s.created_at
)
SELECT status,
       COUNT(*) AS open_shipments,
       MIN(last_seen) AS oldest_activity,
       ROUND(MAX(TIMESTAMPDIFF(HOUR, last_seen, '2026-12-01')) / 24, 1) AS max_days_quiet
FROM last_activity
GROUP BY status;


-- =====================================================================
-- STEP 3. PREVIEW with the revised 3-day rule
-- Result: IN_TRANSIT 2
-- =====================================================================
WITH last_activity AS (
  SELECT s.shipment_id, s.status,
         COALESCE(MAX(e.event_time), s.created_at) AS last_seen
  FROM shipments s
  LEFT JOIN shipment_events e ON e.shipment_id = s.shipment_id
  WHERE s.status IN ('CREATED', 'IN_TRANSIT')
  GROUP BY s.shipment_id, s.status, s.created_at
)
SELECT status, COUNT(*) AS would_change
FROM last_activity
WHERE last_seen < '2026-11-28'
GROUP BY status;


-- =====================================================================
-- STEP 4. BACKUP the exact rows (before any transaction:
--         CREATE TABLE commits implicitly in MySQL)
-- =====================================================================
CREATE TABLE backup_lost_review_20261222 AS
WITH last_activity AS (
  SELECT s.shipment_id, s.status,
         COALESCE(MAX(e.event_time), s.created_at) AS last_seen
  FROM shipments s
  LEFT JOIN shipment_events e ON e.shipment_id = s.shipment_id
  WHERE s.status IN ('CREATED', 'IN_TRANSIT')
  GROUP BY s.shipment_id, s.status, s.created_at
)
SELECT sh.*
FROM shipments sh
JOIN last_activity la ON la.shipment_id = sh.shipment_id
WHERE la.last_seen < '2026-11-28';

-- CHECK: must equal the preview count. Result: 2
SELECT COUNT(*) FROM backup_lost_review_20261222;


-- =====================================================================
-- STEP 5. ATTEMPTED CHANGE: rejected by the status check constraint
-- Kept commented out as a record. Do not run.
-- =====================================================================
-- START TRANSACTION;
-- UPDATE shipments
-- SET status = 'LOST_REVIEW'
-- WHERE shipment_id IN (SELECT shipment_id FROM backup_lost_review_20261222);
-- -> Error 3819: Check constraint 'ck_shipments_status' is violated.
-- ROLLBACK;


-- =====================================================================
-- STEP 6. CHOSEN APPROACH: a separate review queue (non-breaking)
-- =====================================================================
CREATE TABLE shipment_review_queue (
  review_id     INT AUTO_INCREMENT PRIMARY KEY,
  shipment_id   INT UNSIGNED NOT NULL,
  reason        VARCHAR(100) NOT NULL,
  flagged_by    VARCHAR(50)  NOT NULL,
  flagged_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  resolved_at   DATETIME     NULL
);

START TRANSACTION;

INSERT INTO shipment_review_queue (shipment_id, reason, flagged_by)
SELECT shipment_id, 'No scan for 3+ days (possible lost parcel)', 'jagadeesh'
FROM backup_lost_review_20261222;
-- Output panel: 2 row(s) affected.
-- Note: SELECT ROW_COUNT() showed 0 because Workbench runs hidden statements
-- between separately executed statements. Run the INSERT and ROW_COUNT()
-- together (Ctrl + Shift + Enter) for a reliable value.

-- VERIFY: expect 2 rows (shipments 19460 and 19480)
SELECT * FROM shipment_review_queue;

COMMIT;


-- =====================================================================
-- STEP 7. CONFIRM core data is untouched (same five statuses as before)
-- Expect: DELIVERED 18165, FAILED 812, RETURNED 763, IN_TRANSIT 211, CREATED 49
-- =====================================================================
SELECT status, COUNT(*) FROM shipments GROUP BY status;


-- =====================================================================
-- UNDO (keep; run only if asked)
-- =====================================================================
-- DELETE FROM shipment_review_queue
-- WHERE shipment_id IN (SELECT shipment_id FROM backup_lost_review_20261222);