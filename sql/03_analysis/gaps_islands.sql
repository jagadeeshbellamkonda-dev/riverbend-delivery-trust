USE riverbend;

-- =========================================================
-- W6. GAPS AND ISLANDS: longest run of consecutive "missed target" days per region
-- =========================================================
WITH daily AS (
  -- Step 1: one row per region per day
  SELECT m.region_std, s.delivered_date AS day,
         COUNT(*) AS delivered,
         AVG(s.delivered_date > s.promised_date) AS late_rate
  FROM shipments s
  JOIN region_map m ON m.region_raw = LOWER(TRIM(s.region))
  WHERE s.status = 'DELIVERED' AND s.delivered_date IS NOT NULL
    AND s.delivered_date >= DATE(s.created_at)
  GROUP BY m.region_std, s.delivered_date
),
missed AS (
  -- Step 2: keep only the days that missed the target
  -- HINT: the target as a fraction (15%)
  SELECT region_std, day
  FROM daily
  WHERE late_rate > 0.15
),
islands AS (
  -- Step 3: the trick. Within a run of consecutive days, day minus its row number is constant.
  -- HINT: the column that splits rows into one sequence per region
  SELECT region_std, day,
         DATE_SUB(day, INTERVAL ROW_NUMBER() OVER (PARTITION BY region_std ORDER BY day) DAY) AS grp
  FROM missed
),
streaks AS (
  -- Step 4: one row per streak
  SELECT region_std, grp,
         MIN(day) AS streak_start, MAX(day) AS streak_end, COUNT(*) AS days
  FROM islands
  GROUP BY region_std, grp
),
ranked AS (
  -- Step 5: the longest streak per region
  -- HINT: longest first
  SELECT s.*, ROW_NUMBER() OVER (PARTITION BY region_std ORDER BY days desc, streak_start) AS rn
  FROM streaks s
)
SELECT region_std, streak_start, streak_end, days
FROM ranked
WHERE rn = 1
ORDER BY days DESC;