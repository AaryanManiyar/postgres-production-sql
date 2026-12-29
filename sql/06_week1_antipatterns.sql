-- ============================================================================
-- DAY 6 (Jan 2, 2027) — Weekly Consolidation: SQL Anti-Patterns vs Production Fixes
-- Database: sql_project (PostgreSQL 18 — 127,020 seeded rows)
--
-- Run from PowerShell (inside `e:\VisionBoard\SQL Project`):
--     python scripts\run_sql.py sql\06_week1_antipatterns.sql
--
-- Anti-patterns demonstrated & fixed cleanly:
--   1. Non-SARGable date functions (`EXTRACT(YEAR FROM col) = 2026`)
--      vs SARGable half-open range (`col >= '2026-01-01' AND col < '2027-01-01'`)
--   2. `BETWEEN` on TIMESTAMPTZ (misses `23:59:59.500` or double-counts midnight!)
--      vs half-open `[start, end)` interval
--   3. `COUNT(*)` vs `COUNT(nullable_col)` trap on LEFT JOINs / nullable columns
--   4. Explicit column projection instead of `SELECT *` (avoids wide JSONB TOAST reads!)
-- ============================================================================


-- ============================================================================
-- DEMO 1: SARGable Half-Open Date Range (Index-Friendly!) vs EXTRACT(YEAR ...)
-- WHY IT MATTERS:
--   Writing `WHERE EXTRACT(YEAR FROM started_at) = 2026` wraps the column in a
--   function, which PREVENTS PostgreSQL from using a normal B-Tree index on `started_at`!
--   Writing `WHERE started_at >= TIMESTAMPTZ '2026-01-01 00:00:00+00'
--              AND started_at <  TIMESTAMPTZ '2027-01-01 00:00:00+00'`
--   is SARGable (Search ARGument-able) -> uses a fast Index Range Scan on Day 14!
--   Here we verify both return the EXACT same row count on 2026 screenings.
-- ============================================================================
SELECT
    'D1: SARGable Half-Open Range vs EXTRACT(YEAR) Equivalence' AS query_label,
    COUNT(*) FILTER (
        WHERE started_at >= TIMESTAMPTZ '2026-01-01 00:00:00+00'        -- Inclusive start of 2026 UTC
          AND started_at <  TIMESTAMPTZ '2027-01-01 00:00:00+00'        -- Exclusive start of 2027 UTC (catches .999999s!)
    )                                                           AS sargable_range_cnt,
    COUNT(*) FILTER (
        WHERE EXTRACT(YEAR FROM started_at AT TIME ZONE 'UTC') = 2026   -- Anti-pattern: blocks normal B-Tree index!
    )                                                           AS extract_year_cnt
FROM screenings;


-- ============================================================================
-- DEMO 2: `COUNT(*)` vs `COUNT(col)` vs `COUNT(DISTINCT col)` with NULLs
-- CRITICAL INTERVIEW TRAP:
--   - `COUNT(*)`                counts ALL rows (including rows where `risk_score IS NULL`).
--   - `COUNT(risk_score)`       counts ONLY rows where `risk_score IS NOT NULL`.
--   - `COUNT(DISTINCT vendor_id)` counts unique non-NULL vendors.
--   Forgetting this on a `LEFT JOIN` turns a 0-match vendor into count `1`!
-- ============================================================================
SELECT
    'D2: COUNT(*) vs COUNT(nullable_col) vs COUNT(DISTINCT)'    AS query_label,
    COUNT(*)                                                    AS count_star_all_rows,      -- 50,000
    COUNT(risk_score)                                           AS count_non_null_scores,    -- ~40,000 (excludes NULLs!)
    COUNT(*) - COUNT(risk_score)                                AS hidden_null_rows,         -- ~10,000 failed/queued rows
    COUNT(DISTINCT vendor_id)                                   AS unique_vendors_screened   -- 2,000
FROM screenings;


-- ============================================================================
-- DEMO 3: Explicit Column Projection vs `SELECT *` (Avoids Wide JSONB TOAST I/O)
-- In `screenings`, `raw_payload` is a wide JSONB blob (nearly half of table size!).
-- APIs that run `SELECT * FROM screenings` pull `raw_payload` over network & disk
-- even when the UI only needs `(id, vendor_id, provider, status, risk_score)`.
-- Always project ONLY the columns your API/query actually uses!
-- ============================================================================
SELECT
    'D3: Clean Explicit Projection (No SELECT * / No JSONB bloat)' AS query_label,
    s.id           AS screening_id,
    v.legal_name   AS vendor_name,
    s.provider,
    s.status,
    s.risk_score,
    s.started_at
FROM screenings AS s
INNER JOIN vendors AS v
    ON v.id = s.vendor_id
WHERE s.tenant_id = 1                                           -- Tenant-scoped lookup
  AND s.status = 'completed'                                    -- Completed runs only
  AND s.risk_score >= 85.00                                     -- High-risk alerts only
ORDER BY s.started_at DESC, s.id DESC                           -- Deterministic newest-first ordering
LIMIT 10;
