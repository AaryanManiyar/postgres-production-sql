-- ============================================================================
-- DAY 2 (Dec 29, 2026) — Inspect Table Rows, Disk Sizes & 8KB Page Counts
-- Run with: python scripts\run_sql.py sql\02_inspect_table_sizes.sql
--
-- PostgreSQL stores table rows inside fixed 8 KB pages (heap).
-- Large columns (> ~2 KB, like big JSONB payloads) are compressed & moved into
-- a side table called TOAST (The Oversized-Attribute Storage Technique).
-- ============================================================================

SELECT
    c.relname                                         AS table_name,      -- Name of each table in `public` schema
    c.reltuples::BIGINT                               AS est_rows,        -- Planner's estimated row count (updated by ANALYZE)
    c.relpages                                        AS heap_8kb_pages,  -- Exact number of 8 KB disk pages used by table heap
    pg_size_pretty(pg_relation_size(c.oid))           AS table_heap_size, -- Raw table data size (excluding indexes & TOAST)
    pg_size_pretty(pg_indexes_size(c.oid))            AS indexes_size,    -- Disk space used by PK/UNIQUE/secondary B-Tree/GIN indexes
    pg_size_pretty(
        pg_total_relation_size(c.oid)
        - pg_relation_size(c.oid)
        - pg_indexes_size(c.oid)
    )                                                 AS toast_and_fsm,   -- TOAST (oversized JSONB/TEXT) + Free Space / Visibility maps
    pg_size_pretty(pg_total_relation_size(c.oid))     AS total_size       -- Total disk footprint (heap + indexes + TOAST)
FROM pg_class c                                                           -- PostgreSQL system catalog storing every table/index
JOIN pg_namespace n ON n.oid = c.relnamespace                             -- Join schema catalog to filter to `public`
WHERE n.nspname = 'public'                                                -- Only our user tables (skip internal pg_catalog tables)
  AND c.relkind = 'r'                                                     -- 'r' = ordinary relational table (not indexes/views)
ORDER BY pg_total_relation_size(c.oid) DESC;                              -- Largest table first
