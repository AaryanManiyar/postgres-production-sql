-- ============================================================================
-- DAY 4 (Dec 31, 2026) — GROUP BY, HAVING, FILTER (WHERE ...),
--                        ROLLUP, GROUPING SETS & CUBE
-- Database: sql_project (PostgreSQL 18 — 127,020 seeded rows)
--
-- Run all 5 executive reports cleanly from PowerShell (inside `e:\VisionBoard\SQL Project`):
--     python scripts\run_sql.py sql\04_aggregations.sql
--
-- Concepts practiced here:
--   1. FILTER (WHERE ...)    -> PostgreSQL's cleaner, faster alternative to SUM(CASE WHEN ...)
--   2. WHERE vs HAVING       -> WHERE filters raw rows BEFORE grouping; HAVING filters groups AFTER
--   3. GROUP BY ROLLUP       -> hierarchical subtotals (A, B) -> (A) -> () with GROUPING() labels
--   4. GROUPING SETS         -> multiple independent aggregations in ONE table scan (no UNION ALL!)
--   5. GROUP BY CUBE         -> all 2^N subtotal combinations + GROUPING(a, b, c) bitmask
-- ============================================================================


-- ============================================================================
-- QUERY 1: Single-Pass Per-Tenant Screening Health Report (`FILTER (WHERE ...)`)
-- Why `COUNT(*) FILTER (WHERE ...)` instead of running 4 separate queries or
-- verbose `SUM(CASE WHEN ... THEN 1 ELSE 0 END)`?
--   1. Standard SQL:2003 syntax supported natively in PostgreSQL.
--   2. Scans `screenings` ONCE and computes every conditional metric simultaneously.
--   3. Works with ANY aggregate: COUNT, SUM, AVG, MAX, PERCENTILE_CONT, etc.!
-- ============================================================================
SELECT
    'Q1: Tenant Screening Health Report (FILTER WHERE)'                 AS query_label,    -- Section header printed by run_sql.py
    t.id                                                                AS tenant_id,      -- Tenant PK
    t.name                                                              AS tenant_name,    -- Enterprise customer name
    t.region,                                                                              -- Data-residency zone ('EU','IN','US','UK')
    COUNT(s.id)                                                         AS total_runs,     -- All screenings for this tenant
    COUNT(s.id) FILTER (WHERE s.status = 'completed')                   AS completed_cnt,  -- Only completed screenings
    COUNT(s.id) FILTER (WHERE s.status = 'failed')                      AS failed_cnt,     -- Only failed screenings
    COUNT(s.id) FILTER (WHERE s.status IN ('queued', 'running'))        AS in_flight_cnt,  -- Currently queued or running
    ROUND(                                                                                 -- Safe failure rate percentage
        100.0 * COUNT(s.id) FILTER (WHERE s.status = 'failed')
              / NULLIF(COUNT(s.id), 0),                                                    -- NULLIF prevents division-by-zero if a tenant has 0 runs
        2
    )                                                                   AS failure_pct,    -- e.g., 12.79 (%)
    ROUND(AVG(s.risk_score), 2)                                         AS avg_risk_score, -- AVG automatically ignores NULL risk_scores
    ROUND(AVG(s.risk_score) FILTER (WHERE s.risk_score >= 70), 2)       AS avg_high_risk   -- Conditional average using FILTER!
FROM tenants AS t                                                                          -- Start from tenants so 0-screening tenants still appear
LEFT JOIN screenings AS s                                                                  -- LEFT JOIN preserves every tenant
    ON s.tenant_id = t.id                                                                  -- Join on tenant_id
GROUP BY t.id, t.name, t.region                                                            -- Group to 1 executive row per tenant
ORDER BY failure_pct DESC, total_runs DESC;                                                -- Highest failure rate tenants first


-- ============================================================================
-- QUERY 2: `WHERE` vs `HAVING` — Tenants Exceeding Failure & Risk Thresholds
-- INTERVIEW RULE:
--   - `WHERE` filters INDIVIDUAL ROWS *before* `GROUP BY` runs (cannot use AVG/COUNT).
--   - `HAVING` filters AGGREGATED GROUPS *after* `GROUP BY` runs (uses COUNT/AVG/SUM).
-- Note: Our synthetic seeder draws risk_scores across 0..100 (tenant mean ~51.8),
-- so we filter `medium/high/critical` vendors in `WHERE` and use `HAVING` to flag
-- tenants with > 180 failed screenings AND avg risk score > 51.8!
-- ============================================================================
SELECT
    'Q2: Hotspot Tenants (>180 Failed & Avg Risk >51.8 via HAVING)'             AS query_label,
    t.id                                                                        AS tenant_id,
    t.name                                                                      AS tenant_name,
    t.region,
    COUNT(s.id)                                                                 AS scoped_runs,        -- Total runs on medium/high/critical vendors
    COUNT(s.id) FILTER (WHERE s.status = 'failed')                              AS failed_runs,        -- Must exceed 180 (enforced by HAVING)
    ROUND(AVG(s.risk_score), 2)                                                 AS avg_risk_score      -- Must exceed 51.80 (enforced by HAVING)
FROM tenants AS t
INNER JOIN vendors AS v                                                                                -- Link tenant -> its vendors
    ON v.tenant_id = t.id
INNER JOIN screenings AS s                                                                             -- Link vendor -> its screenings
    ON s.vendor_id = v.id
WHERE v.risk_tier IN ('medium', 'high', 'critical')                                                    -- Step 1 (PRE-GROUP): exclude 'low' tier rows
GROUP BY t.id, t.name, t.region                                                                        -- Step 2: aggregate per tenant
HAVING COUNT(s.id) FILTER (WHERE s.status = 'failed') > 180                                            -- Step 3 (POST-GROUP): >180 failed screenings
   AND AVG(s.risk_score) > 51.8                                                                        -- Step 3 (POST-GROUP): above-average risk score
ORDER BY failed_runs DESC, avg_risk_score DESC;                                                        -- Most severe operational hotspots first


-- ============================================================================
-- QUERY 3: Multi-Level Executive Report with `GROUP BY ROLLUP(region, risk_tier)`
-- What `ROLLUP(region, risk_tier)` generates in ONE query:
--   1. Detail rows:     (region, risk_tier)   -> GROUPING(region)=0, GROUPING(risk_tier)=0
--   2. Region subtotal: (region, NULL)        -> GROUPING(region)=0, GROUPING(risk_tier)=1
--   3. Grand total:     (NULL,   NULL)        -> GROUPING(region)=1, GROUPING(risk_tier)=1
--
-- WHY USE `GROUPING(col)` INSTEAD OF `COALESCE(col, 'ALL')`?
--   If a real column can legitimately contain `NULL`, `COALESCE` cannot tell a
--   real `NULL` data value apart from a `ROLLUP` subtotal `NULL`!
--   `GROUPING(col) = 1` guarantees 100% that PostgreSQL generated that `NULL` as a subtotal.
-- ============================================================================
SELECT
    'Q3: Executive Risk Summary by Region & Tier (ROLLUP + GROUPING)'   AS query_label,
    CASE
        WHEN GROUPING(t.region) = 1 THEN '=== ALL REGIONS ==='          -- Grand-total row label
        ELSE t.region                                                   -- Normal region ('EU', 'IN', 'UK', 'US')
    END                                                                 AS region,
    CASE
        WHEN GROUPING(t.region) = 1    THEN 'GRAND TOTAL'               -- Grand-total label
        WHEN GROUPING(v.risk_tier) = 1 THEN 'ALL TIERS (Subtotal)'      -- Region subtotal label
        ELSE v.risk_tier                                                -- Normal tier ('low'..'critical')
    END                                                                 AS risk_tier,
    COUNT(DISTINCT v.id)                                                AS vendor_cnt,         -- Distinct suppliers in this slice
    COUNT(s.id)                                                         AS total_screenings,   -- Total screenings run
    COUNT(s.id) FILTER (WHERE s.status = 'failed')                      AS failed_screenings,  -- Failed screenings
    ROUND(AVG(s.risk_score), 2)                                         AS avg_risk_score      -- Average risk score
FROM tenants AS t
INNER JOIN vendors AS v
    ON v.tenant_id = t.id
LEFT JOIN screenings AS s
    ON s.vendor_id = v.id
GROUP BY ROLLUP(t.region, v.risk_tier)                                  -- Produces detail + region subtotals + grand total in 1 pass!
ORDER BY
    GROUPING(t.region) ASC,                                             -- Put grand total at the very bottom
    t.region ASC,                                                       -- Alphabetical by region (EU, IN, UK, US)
    GROUPING(v.risk_tier) ASC,                                          -- Put each region's subtotal right under its 4 tiers
    CASE v.risk_tier                                                    -- Logical risk ordering instead of alphabetical!
        WHEN 'low'      THEN 1
        WHEN 'medium'   THEN 2
        WHEN 'high'     THEN 3
        WHEN 'critical' THEN 4
        ELSE 5
    END;


-- ============================================================================
-- QUERY 4: `GROUPING SETS` — Findings by `(provider, severity)` AND `(country_code)`
--          in ONE Single Pass (Instead of 3 Separate Queries with `UNION ALL`)!
-- Notice `GROUPING(s.provider, f.severity, v.country_code)`:
--   PostgreSQL returns an integer BITMASK where bit = 1 means "rolled up / omitted":
--     - `(provider, severity)` slice -> provider=0, severity=0, country=1 -> bitmask = 001 (1)
--     - `(country_code)` slice       -> provider=1, severity=1, country=0 -> bitmask = 110 (6)
--     - `()` grand total             -> provider=1, severity=1, country=1 -> bitmask = 111 (7)
-- ============================================================================
SELECT
    'Q4: Findings Summary via GROUPING SETS (1-Pass Multi-Slice)'       AS query_label,
    CASE GROUPING(s.provider, f.severity, v.country_code)               -- Decode bitmask into a clean human-readable slice label
        WHEN 1 THEN 'By Provider + Severity'                            -- Binary 001 -> country_code rolled up
        WHEN 6 THEN 'By Vendor Country'                                 -- Binary 110 -> provider & severity rolled up
        WHEN 7 THEN 'GRAND TOTAL (All Findings)'                        -- Binary 111 -> all 3 rolled up
    END                                                                 AS slice_type,
    COALESCE(s.provider, '-')                                           AS provider,           -- Populated for slice 1
    COALESCE(f.severity::TEXT, '-')                                     AS severity,           -- Populated for slice 1
    COALESCE(v.country_code, '-')                                       AS country_code,       -- Populated for slice 2
    COUNT(*)                                                            AS findings_cnt,       -- Total findings in this slice
    COUNT(*) FILTER (WHERE f.resolved = FALSE)                          AS unresolved_cnt,     -- Open compliance alerts
    ROUND(AVG(f.confidence), 3)                                         AS avg_confidence      -- Mean AI/provider match confidence
FROM screening_findings AS f
INNER JOIN screenings AS s
    ON s.id = f.screening_id
INNER JOIN vendors AS v
    ON v.id = s.vendor_id
GROUP BY GROUPING SETS (                                                -- Compute ALL 3 summary views in a single scan!
    (s.provider, f.severity),                                           -- View A: provider x severity breakdown
    (v.country_code),                                                   -- View B: country breakdown
    ()                                                                  -- View C: overall grand total
)
ORDER BY
    GROUPING(s.provider, f.severity, v.country_code) ASC,               -- Group by slice type cleanly
    findings_cnt DESC;                                                  -- Largest buckets first within each slice


-- ============================================================================
-- QUERY 5: `GROUP BY CUBE(country_code, risk_tier, status)` — Full 3D Cross-Tab
-- Difference between ROLLUP and CUBE:
--   - `ROLLUP(a, b, c)` generates ONLY N+1 = 4 hierarchy levels: (a,b,c), (a,b), (a), ().
--   - `CUBE(a, b, c)`   generates ALL 2^N = 8 combinations:
--       (a,b,c), (a,b), (a,c), (b,c), (a), (b), (c), ()!
--   Great for BI pivot tables (Power BI / Executive Dashboards) — scoped here to
--   3 core markets (`DE`, `IN`, `US`) and filtered to subtotals (`GROUPING > 0`)
--   so you can see every cross-axis rollup cleanly!
-- ============================================================================
SELECT
    'Q5: Executive 3D Subtotals for DE/IN/US (CUBE + Bitmask)'          AS query_label,
    CASE WHEN GROUPING(v.country_code) = 1 THEN 'ALL (DE/IN/US)' ELSE v.country_code END AS country,
    CASE WHEN GROUPING(v.risk_tier)    = 1 THEN 'ALL TIERS'      ELSE v.risk_tier    END AS risk_tier,
    CASE WHEN GROUPING(v.status)       = 1 THEN 'ALL STATUSES'   ELSE v.status       END AS status,
    GROUPING(v.country_code, v.risk_tier, v.status)                     AS grp_bitmask,        -- 1..7 (7 = grand total)
    COUNT(*)                                                            AS vendor_cnt          -- Vendor count in this cube cell
FROM vendors AS v
WHERE v.country_code IN ('DE', 'IN', 'US')                              -- Scope to 3 key markets so CUBE output stays concise
GROUP BY CUBE(v.country_code, v.risk_tier, v.status)                    -- Generate all 8 axis combinations
HAVING GROUPING(v.country_code, v.risk_tier, v.status) IN (3, 5, 6, 7)  -- Show 1-axis marginals (by country / by tier / by status) + Grand Total
ORDER BY
    GROUPING(v.country_code, v.risk_tier, v.status) DESC,               -- Grand total (7) first, then marginals
    vendor_cnt DESC;
