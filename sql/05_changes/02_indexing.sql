USE riverbend;

-- STEP 1. What indexes exist already?
SHOW INDEX FROM shipment_events;

-- STEP 2. A realistic query: out-for-delivery scans in November
-- BEFORE: look at type, key and rows
EXPLAIN
SELECT shipment_id, event_time
FROM shipment_events
WHERE event_type = 'OUT_FOR_DELIVERY'
  AND event_time >= '2026-11-01' AND event_time < '2026-12-01';

-- STEP 3. Add a composite index (equality column first, range column second)
-- HINT: the range column
CREATE INDEX idx_events_type_time ON shipment_events (event_type, event_time);

-- STEP 4. AFTER: run the same EXPLAIN. What changed in type, key and rows?
EXPLAIN
SELECT shipment_id, event_time
FROM shipment_events
WHERE event_type = 'OUT_FOR_DELIVERY'
  AND event_time >= '2026-11-01' AND event_time < '2026-12-01';

-- STEP 5. Break it on purpose (1): a function on the column
EXPLAIN
SELECT shipment_id, event_time
FROM shipment_events
WHERE event_type = 'OUT_FOR_DELIVERY'
  AND DATE_FORMAT(event_time, '%Y-%m') = '2026-11';

-- STEP 6. Break it on purpose (2): skip the first column of the index (leftmost prefix)
EXPLAIN
SELECT shipment_id, event_time
FROM shipment_events
WHERE event_time >= '2026-11-01' AND event_time < '2026-12-01';

-- STEP 7. Measure for real (EXPLAIN ANALYZE runs the query and shows actual time)
EXPLAIN ANALYZE
SELECT shipment_id, event_time
FROM shipment_events
WHERE event_type = 'OUT_FOR_DELIVERY'
  AND event_time >= '2026-11-01' AND event_time < '2026-12-01';

  EXPLAIN ANALYZE
SELECT shipment_id, event_time
FROM shipment_events IGNORE INDEX (idx_events_type_time)
WHERE event_type = 'OUT_FOR_DELIVERY'
  AND event_time >= '2026-11-01' AND event_time < '2026-12-01';


  -- STEP 8. Same query WITHOUT the new index, for comparison
EXPLAIN ANALYZE
SELECT shipment_id, event_time
FROM shipment_events IGNORE INDEX (idx_events_type_time)
WHERE event_type = 'OUT_FOR_DELIVERY'
  AND event_time >= '2026-11-01' AND event_time < '2026-12-01';

-- RESULT: full scan 45.8 ms / 104,290 rows  ->  index range scan 12.3 ms / 3,697 rows
--         (about 3.7x faster, 28x fewer rows read)
-- LESSONS:
--   Step 5: a function on event_time (DATE_FORMAT) uses only the event_type half of the index: 43,754 rows
--   Step 6: event_time alone can't use either index (leftmost prefix rule); full index scan of 104,529
--   Trade-off: faster reads, but slower inserts and more storage; agree new indexes with the customer's DBA