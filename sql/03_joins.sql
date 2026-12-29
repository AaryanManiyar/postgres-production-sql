-- ============================================================================
-- DAY 3 (Dec 30, 2026) — JOIN Semantics, Anti-Joins & Eliminating NULL Traps
-- Database: sql_project (PostgreSQL 18 — 127,020 seeded rows)
--
-- Run all 8 queries cleanly from PowerShell (inside `e:\VisionBoard\SQL Project`):
--     python scripts\run_sql.py sql\03_joins.sql
--
-- Concepts practiced here:
--   1. INNER JOIN           -> keep only matching rows from both tables
--   2. LEFT JOIN ON vs WHERE -> why filtering the right table in WHERE breaks LEFT JOIN
--   3. Anti-Join (NOT EXISTS) -> find rows with NO matching child row (safe with NULLs)
--   4. NOT IN NULL Trap     -> prove why `x NOT IN (subquery with NULL)` returns 0 rows
--   5. Cross-Tenant Audit   -> detect multi-tenant foreign-key isolation mismatches
--   6. JOIN LATERAL         -> correlated per-row "Top-1 most recent" lookup
--   7. Multi-Provider EXISTS -> vendors failing across MULTIPLE independent providers
--   8. FULL OUTER JOIN      -> compare two time windows (Q1 vs Q2) for added/dropped vendors
-- ============================================================================


-- ============================================================================
-- QUERY 1: Active vendors with their tenant name & region (INNER JOIN)
-- Why INNER JOIN? Every vendor MUST belong to a tenant (NOT NULL FK), so we
-- only want matching (vendor, tenant) pairs where the vendor is currently active.
-- ============================================================================
SELECT
    'Q1: Active vendors + tenant (INNER JOIN)' AS query_label, -- Label printed by run_sql.py so you know which query output this is
    v.id           AS vendor_id,                                -- Vendor primary key
    v.legal_name   AS vendor_name,                              -- Supplier legal name
    v.country_code,                                             -- 2-letter ISO country code ('DE', 'IN', 'US', ...)
    v.risk_tier,                                                -- Supplier risk classification ('low'..'critical')
    t.name         AS tenant_name,                              -- Enterprise SaaS customer name from tenants table
    t.region       AS tenant_region,                            -- Tenant data-residency region ('EU', 'IN', 'US', 'UK')
    t.plan_tier                                                 -- Tenant subscription plan ('starter', 'growth', 'enterprise')
FROM vendors AS v                                               -- Base table aliased as `v`
INNER JOIN tenants AS t                                         -- INNER JOIN keeps rows where v.tenant_id matches t.id
    ON t.id = v.tenant_id                                       -- Explicit join condition (always prefer explicit ON over comma joins)
WHERE v.status = 'active'                                       -- Filter AFTER joining to keep only active suppliers
ORDER BY v.id                                                   -- Deterministic sort order for reproducible output
LIMIT 10;                                                       -- Preview first 10 active vendors


-- ============================================================================
-- QUERY 2A (CORRECT): All vendors & count of FAILED screenings (including 0!)
-- CRITICAL LESSON:
--   In a LEFT JOIN, put filters on the RIGHT table (`s.status = 'failed'`)
--   inside the `ON` clause — NEVER in the `WHERE` clause!
--   Because putting `s.status = 'failed'` in `ON` happens DURING the join,
--   vendors with 0 failed screenings are preserved with `s.id = NULL`, and
--   `COUNT(s.id)` safely counts non-NULL values -> returning `0`!
-- ============================================================================
SELECT
    'Q2A: LEFT JOIN (filter in ON — CORRECT, keeps 0s)' AS query_label, -- Correct LEFT JOIN pattern
    COUNT(*)                                            AS total_vendors_returned, -- Must be ALL 2,000 vendors!
    COUNT(*) FILTER (WHERE failed_cnt = 0)              AS vendors_with_zero_failed, -- Vendors that would be LOST if filtered in WHERE
    COUNT(*) FILTER (WHERE failed_cnt > 0)              AS vendors_with_failures     -- Vendors with >= 1 failed screening
FROM (
    SELECT
        v.id,                                                   -- Vendor ID
        COUNT(s.id) AS failed_cnt                               -- COUNT(s.id) ignores NULLs (unlike COUNT(*) which would count 1!)
    FROM vendors AS v                                           -- LEFT table: keep ALL 2,000 vendors
    LEFT JOIN screenings AS s                                   -- RIGHT table: attach ONLY failed screenings
        ON  s.vendor_id = v.id                                  -- Match vendor -> screening
        AND s.status = 'failed'                                 -- RIGHT-table filter INSIDE `ON` preserves unmatched vendors!
    GROUP BY v.id                                               -- One output row per vendor
) AS per_vendor;


-- ============================================================================
-- QUERY 2B (BUG PROOF): What happens if you put `s.status = 'failed'` in WHERE?
--   The `WHERE` clause executes AFTER the `LEFT JOIN`.
--   For vendors with 0 failed screenings, `s.status` is `NULL`.
--   `NULL = 'failed'` evaluates to UNKNOWN (falsy) -> Postgres drops those rows!
--   Your `LEFT JOIN` silently turned into an `INNER JOIN`, losing 94 vendors!
-- ============================================================================
SELECT
    'Q2B: LEFT JOIN (filter in WHERE — BUG! drops 0s)' AS query_label,  -- Intentionally broken query to prove the pitfall
    COUNT(*)                                           AS total_vendors_returned, -- Drops from 2,000 down to ~1,906!
    COUNT(*) FILTER (WHERE failed_cnt = 0)             AS vendors_with_zero_failed -- Always 0 because WHERE killed them!
FROM (
    SELECT
        v.id,                                                   -- Vendor ID
        COUNT(s.id) AS failed_cnt                               -- Count of failed screenings
    FROM vendors AS v                                           -- LEFT table
    LEFT JOIN screenings AS s                                   -- Intended as LEFT JOIN...
        ON s.vendor_id = v.id                                   -- Join only on vendor_id
    WHERE s.status = 'failed'                                   -- BUG: filters OUT NULLs from unmatched rows -> acts like INNER JOIN!
    GROUP BY v.id                                               -- Group per vendor
) AS broken_per_vendor;


-- ============================================================================
-- QUERY 2C: Sample vendors with 0 failed screenings + completed count (LEFT JOIN)
-- Shows actual rows with `failed_screenings = 0` alongside their `completed` count.
-- ============================================================================
SELECT
    'Q2C: Sample vendors with 0 failed screenings' AS query_label,
    v.id                                            AS vendor_id,
    v.legal_name,
    v.risk_tier,
    COUNT(s.id) FILTER (WHERE s.status = 'completed') AS completed_screenings, -- Count completed screenings (0 if none)
    COUNT(s.id) FILTER (WHERE s.status = 'failed')    AS failed_screenings     -- Count failed screenings (0 if none)
FROM vendors AS v                                                              -- Keep every vendor
LEFT JOIN screenings AS s                                                      -- Attach all screenings for that vendor
    ON s.vendor_id = v.id                                                      -- No right-table filter in WHERE!
GROUP BY v.id, v.legal_name, v.risk_tier                                       -- One row per vendor
HAVING COUNT(s.id) FILTER (WHERE s.status = 'failed') = 0                      -- Show vendors with exactly 0 failed screenings
ORDER BY completed_screenings ASC, v.id ASC                                    -- Lowest completed count first
LIMIT 10;


-- ============================================================================
-- QUERY 3: Anti-Join — Active vendors NEVER screened by 'dow_jones' (NOT EXISTS)
-- Why NOT EXISTS?
--   1. Semi/anti-join short-circuits as soon as Postgres finds ONE match.
--   2. Immune to the SQL 3-valued logic NULL trap (unlike NOT IN).
--   3. Expresses intent cleanly ("where no Dow Jones screening exists for this vendor").
-- ============================================================================
SELECT
    'Q3: Active vendors NEVER screened by dow_jones (NOT EXISTS)' AS query_label,
    v.id           AS vendor_id,                                -- Active vendor missing Dow Jones coverage
    v.tenant_id,                                                -- Which tenant owns this unscreened vendor
    v.legal_name,                                               -- Supplier name
    v.country_code,                                             -- Supplier country
    v.risk_tier                                                 -- Risk tier (high/critical here = urgent compliance gap!)
FROM vendors AS v                                               -- Outer table: all vendors
WHERE v.status = 'active'                                       -- Only care about currently active vendors
  AND NOT EXISTS (                                              -- Anti-join: keep vendor ONLY if subquery returns 0 rows
      SELECT 1                                                  -- `SELECT 1` is standard idiom (Postgres ignores selected columns inside EXISTS)
      FROM screenings AS s                                      -- Check screenings table
      WHERE s.vendor_id = v.id                                  -- Correlate to the outer vendor row
        AND s.provider = 'dow_jones'                            -- Specifically check Dow Jones provider
  )
ORDER BY v.id;                                                  -- Ordered list of compliance gaps


-- ============================================================================
-- QUERY 4A (NULL TRAP DEMO): `NOT IN` when subquery contains ANY `NULL`!
-- Goal: Find "leaf" vendors that are NOT the `parent_vendor_id` of any other vendor.
-- BUG:  Because root vendors have `parent_vendor_id IS NULL`, the subquery returns
--       `(1, 2, 5, ..., NULL)`.
--       In SQL 3-valued logic:
--         `v.id NOT IN (1, 2, NULL)` expands to:
--         `v.id <> 1 AND v.id <> 2 AND v.id <> NULL`
--       Since `v.id <> NULL` is ALWAYS `UNKNOWN`, the whole `AND` becomes `UNKNOWN`!
--       Result: **0 ROWS RETURNED** — a silent production bug!
-- ============================================================================
SELECT
    'Q4A: NOT IN with NULLs (BUG! Always returns 0 rows)' AS query_label,
    COUNT(*)                                              AS leaf_vendors_found -- Will be 0 even though ~1,400+ leaf vendors exist!
FROM vendors AS v
WHERE v.id NOT IN (                                             -- DANGEROUS whenever the subquery column is nullable!
    SELECT parent_vendor_id                                     -- Contains 1,307 NULLs!
    FROM vendors                                                -- Any single NULL poisons the entire NOT IN check
);


-- ============================================================================
-- QUERY 4B (FIXED): Same question solved safely with `NOT EXISTS`
-- `NOT EXISTS` checks whether any row matches `child.parent_vendor_id = v.id`.
-- Rows where `child.parent_vendor_id IS NULL` simply don't match (`NULL = v.id`
-- is UNKNOWN), so they are ignored safely instead of poisoning the whole query!
-- ============================================================================
SELECT
    'Q4B: NOT EXISTS fix (CORRECT leaf vendor count)' AS query_label,
    COUNT(*)                                          AS leaf_vendors_found -- Real count of vendors with no subsidiaries!
FROM vendors AS v                                               -- Candidate leaf vendor
WHERE NOT EXISTS (                                              -- True when NO other vendor lists `v.id` as its parent
    SELECT 1
    FROM vendors AS child                                       -- Self-reference to vendors table as `child`
    WHERE child.parent_vendor_id = v.id                         -- NULL parent_vendor_id safely never equals v.id
);


-- ============================================================================
-- QUERY 5: Multi-Tenant Data Integrity Check (Cross-Tenant Leak Audit)
-- Because `screenings.tenant_id` is denormalized alongside `vendors.tenant_id`,
-- a bug in application code could accidentally link Tenant A's screening to
-- Tenant B's vendor. This query audits every screening row — MUST return 0!
-- ============================================================================
SELECT
    'Q5: Cross-tenant mismatch audit (MUST be 0)' AS query_label,
    COUNT(*)                                      AS mismatched_rows -- Expected: 0 (healthy multi-tenant isolation)
FROM screenings AS s                                            -- All 50,000 screenings
INNER JOIN vendors AS v                                         -- Join each screening to its vendor
    ON v.id = s.vendor_id                                       -- Match on vendor FK
WHERE s.tenant_id <> v.tenant_id;                               -- Flag any row where screening tenant != vendor tenant


-- ============================================================================
-- QUERY 6: `JOIN LATERAL` — Single Most Recent Screening per Vendor (Tenant #1)
-- Why LATERAL?
--   A normal subquery in `FROM` cannot reference columns from earlier tables.
--   `LEFT JOIN LATERAL (...)` allows the inner subquery to reference `v.id`
--   from the outer `vendors` row — like a clean correlated "for-each vendor,
--   grab its Top-1 latest screening" loop optimized by PostgreSQL!
-- ============================================================================
SELECT
    'Q6: Latest screening per vendor in Tenant #1 (JOIN LATERAL)' AS query_label,
    v.id               AS vendor_id,                            -- Vendor ID (Tenant #1)
    v.legal_name,                                               -- Supplier name
    v.risk_tier,                                                -- Vendor risk tier
    latest.id          AS latest_screening_id,                  -- Most recent screening ID (NULL if never screened)
    latest.provider    AS latest_provider,                      -- Provider used in most recent screening
    latest.status      AS latest_status,                        -- Status of most recent screening
    latest.risk_score  AS latest_risk_score,                    -- Latest risk score
    latest.started_at  AS latest_started_at                     -- Timestamp of latest screening
FROM vendors AS v                                               -- All vendors belonging to Tenant #1
LEFT JOIN LATERAL (                                             -- LEFT JOIN LATERAL keeps vendors even if they have 0 screenings
    SELECT
        s.id,                                                   -- Screening ID
        s.provider,                                             -- Provider name
        s.status,                                               -- Screening status
        s.risk_score,                                           -- Risk score
        s.started_at                                            -- Start timestamp
    FROM screenings AS s                                        -- Scan screenings for THIS vendor only
    WHERE s.vendor_id = v.id                                    -- Correlated reference to outer table `v` (enabled by LATERAL!)
    ORDER BY s.started_at DESC, s.id DESC                       -- Newest screening first (tie-break on id for determinism)
    LIMIT 1                                                     -- Keep ONLY the single most recent screening
) AS latest ON TRUE                                             -- `ON TRUE` is required syntax for LEFT JOIN LATERAL
WHERE v.tenant_id = 1                                           -- Scope cleanly to Tenant #1
ORDER BY v.id                                                   -- Deterministic order
LIMIT 10;                                                       -- Preview first 10 vendors of Tenant #1


-- ============================================================================
-- QUERY 7: High-Risk Vendors with Unresolved Severity >= 4 Findings Across
--          BOTH `dow_jones` AND `sayari` (Multi-Provider Risk Correlation)
-- Real B2B Compliance Use Case (just like Certa.ai!):
--   Single-provider hits can be false positives; vendors flagged with high
--   severity (4 or 5) by TWO independent providers need immediate escalation!
-- ============================================================================
SELECT
    'Q7: Vendors with unresolved sev>=4 in BOTH dow_jones & sayari' AS query_label,
    v.id           AS vendor_id,                                -- Escalated vendor ID
    v.tenant_id,                                                -- Owning tenant
    v.legal_name,                                               -- Supplier legal name
    v.country_code,                                             -- Country
    v.risk_tier                                                 -- Risk tier
FROM vendors AS v                                               -- Check every vendor
WHERE EXISTS (                                                  -- Condition 1: unresolved high-severity finding from Dow Jones
    SELECT 1
    FROM screenings AS s
    INNER JOIN screening_findings AS f
        ON f.screening_id = s.id                                -- Link finding -> its screening
    WHERE s.vendor_id = v.id                                    -- For this vendor
      AND s.provider = 'dow_jones'                              -- From Dow Jones
      AND f.resolved = FALSE                                    -- Still unresolved
      AND f.severity >= 4                                       -- High (4) or Critical (5)
)
  AND EXISTS (                                                  -- Condition 2: unresolved high-severity finding from Sayari
    SELECT 1
    FROM screenings AS s
    INNER JOIN screening_findings AS f
        ON f.screening_id = s.id                                -- Link finding -> its screening
    WHERE s.vendor_id = v.id                                    -- For this same vendor
      AND s.provider = 'sayari'                                 -- From Sayari
      AND f.resolved = FALSE                                    -- Still unresolved
      AND f.severity >= 4                                       -- High (4) or Critical (5)
)
ORDER BY v.id                                                   -- Deterministic output
LIMIT 15;                                                       -- Preview top 15 escalated vendors


-- ============================================================================
-- QUERY 8: `FULL OUTER JOIN` — Compare Vendors Screened in Q1 2026 vs Q2 2026
-- Goal: Identify supplier churn across quarters:
--   - Retained (screened in BOTH Q1 and Q2)
--   - Dropped  (screened in Q1, NOT screened in Q2 -> q2.vendor_id IS NULL)
--   - Newly Added (NOT screened in Q1, screened in Q2 -> q1.vendor_id IS NULL)
-- ============================================================================
WITH q1_vendors AS (                                            -- Distinct vendors screened during Q1 2026 (Jan–Mar)
    SELECT
        vendor_id,
        COUNT(*) AS q1_screenings                               -- Number of Q1 screenings per vendor
    FROM screenings
    WHERE started_at >= TIMESTAMPTZ '2026-01-01 00:00:00+00'    -- Inclusive start of Q1 2026 (UTC)
      AND started_at <  TIMESTAMPTZ '2026-04-01 00:00:00+00'    -- Exclusive end of Q1 2026 (avoids 23:59:59.999 bugs!)
    GROUP BY vendor_id
),
q2_vendors AS (                                                 -- Distinct vendors screened during Q2 2026 (Apr–Jun)
    SELECT
        vendor_id,
        COUNT(*) AS q2_screenings                               -- Number of Q2 screenings per vendor
    FROM screenings
    WHERE started_at >= TIMESTAMPTZ '2026-04-01 00:00:00+00'    -- Inclusive start of Q2 2026 (UTC)
      AND started_at <  TIMESTAMPTZ '2026-07-01 00:00:00+00'    -- Exclusive end of Q2 2026
    GROUP BY vendor_id
)
SELECT
    'Q8: Q1 vs Q2 2026 Vendor Churn (FULL OUTER JOIN)'          AS query_label,
    COUNT(*) FILTER (WHERE q1.vendor_id IS NOT NULL AND q2.vendor_id IS NOT NULL) AS retained_both_quarters, -- Present in Q1 & Q2
    COUNT(*) FILTER (WHERE q1.vendor_id IS NOT NULL AND q2.vendor_id IS NULL)     AS dropped_in_q2,          -- Present in Q1 only
    COUNT(*) FILTER (WHERE q1.vendor_id IS NULL     AND q2.vendor_id IS NOT NULL) AS newly_added_in_q2,      -- Present in Q2 only
    COUNT(*)                                                                      AS total_unique_vendors    -- Union of Q1 & Q2
FROM q1_vendors AS q1                                           -- Left set: Q1 vendors
FULL OUTER JOIN q2_vendors AS q2                                -- FULL OUTER JOIN keeps matches + left-only + right-only!
    ON q1.vendor_id = q2.vendor_id;                             -- Match on vendor_id
