-- ============================================================================
-- DAY 5 (Jan 1, 2027) — NULL Handling (COALESCE, NULLIF, IS DISTINCT FROM),
--                       CASE WHEN, date_trunc, INTERVAL & generate_series
-- Database: sql_project (PostgreSQL 18 — 127,020 seeded rows)
--
-- Run all 5 SLA & date queries cleanly from PowerShell (inside `e:\VisionBoard\SQL Project`):
--     python scripts\run_sql.py sql\05_sla_dates.sql
--
-- Concepts practiced here:
--   1. INTERVAL + CASE WHEN       -> bucket turnaround duration (`completed_at - started_at`)
--   2. NULLIF + COALESCE          -> crash-proof division-by-zero handling on empty groups
--   3. IS DISTINCT FROM           -> NULL-safe equality / inequality comparison
--   4. generate_series + date_trunc -> zero-filled monthly calendar spine (missing months -> 0)
--   5. Business-day SLA math      -> exclude Saturdays & Sundays via `EXTRACT(ISODOW FROM d) < 6`
-- ============================================================================


-- ============================================================================
-- QUERY 1: Screening Turnaround SLA Buckets (`INTERVAL` + `CASE WHEN`)
-- Computes `completed_at - started_at` for all 50,000 screenings and classifies
-- each run into 4 operational SLA tiers:
--   - Incomplete          : completed_at IS NULL (still queued/running)
--   - < 1h (Fast)         : finished in under 1 hour
--   - 1–24h (Normal)      : finished between 1 hour and 24 hours (inclusive)
--   - > 24h (SLA Breach)  : took longer than 24 hours
-- ============================================================================
SELECT
    'Q1: Screening Turnaround SLA Buckets (CASE WHEN + INTERVAL)' AS query_label, -- Section header printed by run_sql.py
    CASE
        WHEN completed_at IS NULL                                 THEN '4. Incomplete (NULL completed_at)' -- Check NULL FIRST!
        WHEN completed_at - started_at <  INTERVAL '1 hour'       THEN '1. < 1h (Fast)'                    -- Sub-hour turnaround
        WHEN completed_at - started_at <= INTERVAL '24 hours'     THEN '2. 1-24h (Normal)'                 -- Within 24h SLA
        ELSE                                                           '3. > 24h (SLA Breach)'             -- Exceeded 24h SLA
    END                                                           AS sla_bucket,
    COUNT(*)                                                      AS screenings_cnt,                       -- Runs in this bucket
    ROUND(100.0 * COUNT(*) / NULLIF(SUM(COUNT(*)) OVER (), 0), 2) AS pct_of_total,                         -- Share of all 50k runs
    ROUND(                                                                                                 -- Mean duration in hours
        AVG(EXTRACT(EPOCH FROM (completed_at - started_at)) / 3600.0)::NUMERIC,                            -- EPOCH converts INTERVAL -> seconds
        2
    )                                                             AS avg_hours
FROM screenings
GROUP BY sla_bucket                                                                                        -- Postgres lets GROUP BY use SELECT alias
ORDER BY sla_bucket ASC;


-- ============================================================================
-- QUERY 2: Safe Division (`NULLIF` + `COALESCE`) & NULL-Safe Comparisons (`IS DISTINCT FROM`)
-- Why `NULLIF(denominator, 0)`?
--   - `NULLIF(x, 0)` returns `NULL` when `x = 0`, and `x` otherwise.
--   - Dividing by `NULL` safely yields `NULL` (NEVER crashes with `division by zero`!).
--   - Wrapping in `COALESCE(..., 0.00)` turns that `NULL` into a clean `0.00%` for APIs/dashboards.
-- Notice we include a synthetic empty provider `'lexisnexis'` via `VALUES` to PROVE
-- a 0-row group safely produces `0.00%` instead of throwing an error!
-- ============================================================================
WITH provider_catalog(provider) AS (                                            -- Fixed catalog of 5 providers (1 has 0 runs!)
    VALUES ('dow_jones'), ('dnb'), ('sayari'), ('clearbit'), ('lexisnexis')     -- 'lexisnexis' has 0 rows in screenings -> tests NULLIF!
)
SELECT
    'Q2: Crash-Proof Failure Rate via NULLIF + COALESCE'          AS query_label,
    p.provider,                                                                 -- Provider name from catalog
    COUNT(s.id)                                                   AS total_runs,-- 0 for 'lexisnexis'
    COUNT(s.id) FILTER (WHERE s.status = 'failed')                AS failed_runs,
    COALESCE(                                                                   -- Turn NULL (from 0/NULL) into clean 0.00
        ROUND(
            100.0 * COUNT(s.id) FILTER (WHERE s.status = 'failed')
                  / NULLIF(COUNT(s.id), 0),                                     -- Prevents Postgres `ERROR: division by zero`!
            2
        ),
        0.00
    )                                                             AS failure_rate_pct,
    COUNT(s.id) FILTER (WHERE s.risk_score IS DISTINCT FROM 0)    AS non_zero_or_null_score_cnt -- NULL-safe inequality!
FROM provider_catalog AS p
LEFT JOIN screenings AS s                                                       -- LEFT JOIN preserves 'lexisnexis' with 0 rows
    ON s.provider = p.provider
GROUP BY p.provider
ORDER BY total_runs DESC, p.provider ASC;


-- ============================================================================
-- QUERY 3: Zero-Filled Monthly Time-Series (`generate_series` + `date_trunc` + `LEFT JOIN`)
-- CLASSIC ANALYTICS BUG:
--   `SELECT date_trunc('month', started_at), COUNT(*) FROM screenings GROUP BY 1`
--   SILENTLY DROPS any calendar month that had 0 screenings -> broken charts!
-- PRODUCTION FIX:
--   Generate an unbroken monthly calendar spine with `generate_series(...)`,
--   then `LEFT JOIN` aggregated monthly data onto the spine and `COALESCE(..., 0)`!
--   Here we extend the spine to `2027-02-01` so you see `2027-01` & `2027-02` cleanly show `0`!
-- ============================================================================
WITH month_spine AS (                                                           -- Unbroken sequence of month start dates
    SELECT
        generate_series(
            TIMESTAMPTZ '2024-12-01 00:00:00+00',                               -- Start month (first month of seeded data)
            TIMESTAMPTZ '2027-02-01 00:00:00+00',                               -- End month (includes 2 zero-activity future months!)
            INTERVAL '1 month'                                                  -- Step by 1 calendar month
        ) AS month_start
),
monthly_agg AS (                                                                -- Pre-aggregate screenings by UTC month
    SELECT
        date_trunc('month', started_at AT TIME ZONE 'UTC') AT TIME ZONE 'UTC' AS month_start, -- Bucket every timestamp to 1st of month UTC
        COUNT(*)                                                              AS total_runs,
        COUNT(*) FILTER (WHERE status = 'failed')                             AS failed_runs,
        ROUND(AVG(risk_score), 2)                                             AS avg_risk_score
    FROM screenings
    GROUP BY 1
)
SELECT
    'Q3: Zero-Filled Monthly Screening Volume (generate_series)' AS query_label,
    TO_CHAR(ms.month_start AT TIME ZONE 'UTC', 'YYYY-MM')        AS year_month, -- Clean 'YYYY-MM' label for dashboards
    COALESCE(ma.total_runs, 0)                                   AS total_runs, -- 0 instead of missing row!
    COALESCE(ma.failed_runs, 0)                                  AS failed_runs,
    COALESCE(ma.avg_risk_score, 0.00)                            AS avg_risk_score
FROM month_spine AS ms                                                          -- Calendar spine is the LEFT table
LEFT JOIN monthly_agg AS ma                                                     -- Attach real metrics where they exist
    ON ma.month_start = ms.month_start
ORDER BY ms.month_start DESC                                                    -- Newest months first (shows 2027-02 & 2027-01 = 0!)
LIMIT 12;


-- ============================================================================
-- QUERY 4: Business-Day SLA Turnaround (Excluding Saturdays & Sundays!)
-- Uses `generate_series(started_at::date, completed_at::date, INTERVAL '1 day')`
-- inside a `LATERAL` subquery and filters `EXTRACT(ISODOW FROM d) < 6`:
--   - ISO day-of-week (`ISODOW`): Monday = 1 ... Friday = 5, Saturday = 6, Sunday = 7!
--   - Notice we subtract 1 (or start at `started_at::date + 1`) so a screening
--     started & completed on the SAME weekday has `0` business-day delay, and a
--     Friday -> Monday screening has `1` business day (NOT 3 calendar days!).
-- ============================================================================
WITH sample_completed AS (                                                      -- Sample 20 completed screenings crossing weekends + weekdays
    SELECT
        s.id,
        s.provider,
        s.started_at,
        s.completed_at,
        (s.completed_at::date - s.started_at::date) AS calendar_days            -- Raw calendar day difference (includes Sat/Sun)
    FROM screenings AS s
    WHERE s.status = 'completed'                                                -- Only completed runs have a valid completed_at
      AND s.completed_at IS NOT NULL
      AND EXTRACT(ISODOW FROM s.started_at AT TIME ZONE 'UTC') = 5              -- Pick Friday starts so weekend exclusion is super obvious!
      AND (s.completed_at::date - s.started_at::date) >= 1                      -- Crossed at least into Saturday/Sunday/Monday
    ORDER BY s.id
    LIMIT 10
)
SELECT
    'Q4: Friday->Weekend Business-Day SLA Delay (ISODOW < 6)'    AS query_label,
    sc.id                                                        AS screening_id,
    sc.provider,
    TO_CHAR(sc.started_at   AT TIME ZONE 'UTC', 'Dy YYYY-MM-DD HH24:MI') AS started_utc,   -- Shows 'Fri ...'
    TO_CHAR(sc.completed_at AT TIME ZONE 'UTC', 'Dy YYYY-MM-DD HH24:MI') AS completed_utc, -- Shows 'Sat/Sun/Mon ...'
    sc.calendar_days,                                                                      -- Includes Sat/Sun
    biz.business_days                                                                      -- Excludes Sat (6) & Sun (7)!
FROM sample_completed AS sc
CROSS JOIN LATERAL (                                                            -- Compute exact Mon-Fri days strictly after start_date up to end_date
    SELECT COUNT(*) AS business_days
    FROM generate_series(
        (sc.started_at AT TIME ZONE 'UTC')::date + 1,                           -- Start counting from the day AFTER started_at
        (sc.completed_at AT TIME ZONE 'UTC')::date,                             -- Inclusive of completed_at date
        INTERVAL '1 day'
    ) AS d
    WHERE EXTRACT(ISODOW FROM d) < 6                                            -- Keep ONLY Mon(1)..Fri(5); ignore Sat(6) & Sun(7)
) AS biz
ORDER BY sc.id;


-- ============================================================================
-- QUERY 5: Provider-Level Business-Day SLA Summary Across ALL Completed Runs
-- Aggregates calendar days vs business days across all ~40,000 completed runs
-- so ops leadership can compare real SLA turnaround per external provider!
-- ============================================================================
SELECT
    'Q5: Provider Business-Day SLA Summary (All Completed Runs)' AS query_label,
    s.provider,
    COUNT(*)                                                     AS completed_runs,
    ROUND(AVG((s.completed_at AT TIME ZONE 'UTC')::date - (s.started_at AT TIME ZONE 'UTC')::date), 2) AS avg_calendar_days,
    ROUND(AVG(biz.business_days), 2)                             AS avg_business_days,     -- Always <= avg_calendar_days!
    MAX(biz.business_days)                                       AS max_business_days,
    COUNT(*) FILTER (WHERE s.completed_at - s.started_at > INTERVAL '24 hours') AS sla_breaches_gt_24h
FROM screenings AS s
CROSS JOIN LATERAL (
    SELECT COUNT(*) AS business_days
    FROM generate_series(
        (s.started_at AT TIME ZONE 'UTC')::date + 1,
        (s.completed_at AT TIME ZONE 'UTC')::date,
        INTERVAL '1 day'
    ) AS d
    WHERE EXTRACT(ISODOW FROM d) < 6                                            -- Exclude Saturday (6) and Sunday (7)
) AS biz
WHERE s.status = 'completed'
  AND s.completed_at IS NOT NULL
GROUP BY s.provider
ORDER BY avg_business_days DESC;
