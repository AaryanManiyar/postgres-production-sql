# PostgreSQL Query & Load Benchmarks Log

> Fill this table in as you execute Days 2, 13, 14, 15, 17, and 18. Real numbers from your own `EXPLAIN (ANALYZE, BUFFERS)` runs become strong resume & interview talking points!

## 1. Table Sizes (Day 2 & Day 13)
| Table | Row Count (Day 2) | 8 KB Pages (Day 2) | Heap / Indexes / Total (Day 2) | Row Count (Day 13) | Table + Index Size |
|---|---:|---:|---|---:|---:|
| `tenants` | 20 | 1 | 8 kB / 32 kB / **48 kB** | 20 | — |
| `vendors` | 2,000 | 44 | 352 kB / 232 kB / **592 kB** | 20,000 | — |
| `screenings` | 50,000 | 1,680 | 13 MB / 1.1 MB / **14 MB** | 500,000 | — |
| `screening_findings` | 25,000 | 280 | 2.2 MB / 568 kB / **2.8 MB** | 250,000 | — |
| `audit_logs` | 50,000 | 1,176 | 9.4 MB / 1.1 MB / **10 MB** | 500,000 | — |
| **Total** | **127,020** | **3,181** | **~27.4 MB** *(seeded in 4.48s via `COPY` — 28,345 rows/sec)* | **1,270,020** | — |

## 1B. Day 3 JOIN Baselines (Unindexed, 127,020 Rows)
| Query (`sql/03_joins.sql`) | Top Plan Node | Planning (ms) | Execution (ms) | Observation |
|---|---|---:|---:|---|
| Q3: Anti-join (`NOT EXISTS` `dow_jones`) | Hash Anti Join | 2.58 | **8.88** | Fast single hash pass over `screenings` (3 active unscreened vendors) |
| Q6: `LEFT JOIN LATERAL` latest screening (Tenant #1) | Nested Loop (Seq Scan × 100) | 0.17 | **329.35** | **Huge indexing target for Day 14!** No `(vendor_id, started_at DESC)` index yet -> 100 full scans of 50k rows |
| Q7: Multi-provider unresolved `severity >= 4` | Hash Semi Join | 1.83 | **17.85** | 278 escalated vendors flagged across both `dow_jones` & `sayari` |

## 1C. Day 4 Analytical Aggregation Baselines (127,020 Rows)
| Query (`sql/04_aggregations.sql`) | Top Plan Node | Execution (ms) | Observation |
|---|---|---:|---|
| Q1: Per-tenant `COUNT(*) FILTER (WHERE ...)` | Aggregate (Hash Join) | **19.15** | Single-pass health dashboard over 50k screenings across all 20 tenants |
| Q3: `GROUP BY ROLLUP(region, risk_tier)` | MixedAggregate / Sort | **65.20** | 21 rows (16 detail + 4 region subtotals + 1 grand total) with `GROUPING()` labels |
| Q4: `GROUPING SETS ((provider, severity), (country_code), ())` | Aggregate (Hash Join) | **30.38** | 3 independent analytical slices over 25k findings in ONE scan (no `UNION ALL`) |

## 1D. Day 5–6 SLA Turnaround, Time-Series & Week 1 Consolidation (127,020 Rows)
| File / Query | Key Metric Verified | Result |
|---|---|---|
| `sql/05_sla_dates.sql` Q1 (SLA Buckets) | All 50,000 screenings partitioned | `<1h`: 7,088 (14.18%) • `1-24h`: 22,942 (45.88%) • `>24h`: 15,979 (31.96%) • Incomplete: 3,991 (7.98%) |
| `sql/05_sla_dates.sql` Q2 (`NULLIF`) | 0-row provider safety | `'lexisnexis'` (0 runs) safely returns `0.00%` (zero division-by-zero) |
| `sql/05_sla_dates.sql` Q3 (`generate_series`) | 27-month spine (`2024-12`..`2027-02`) | Zero-activity months `2027-01` & `2027-02` preserved as `0`; total = 50,000 |
| `sql/05_sla_dates.sql` Q5 (Business Days) | Sat/Sun excluded (`ISODOW < 6`) | Avg `0.84` calendar days vs `0.61` business days across ~40k completed runs |
| `sql/06_week1_antipatterns.sql` + `notes/week1_drills.md` | Week 1 test suite + 8 DataLemur solutions | **84/84 pytest checks passing in 1.11s** |

## 2. Query Optimization Benchmarks (Days 13–15, 500k Rows)
| Query | Baseline Scan | Baseline (ms) | Baseline Buffers | Index Added | Optimized Scan | Optimized (ms) | Speedup |
|---|---|---:|---:|---|---|---:|---:|
| Q1: Tenant latest 25 screenings | Seq Scan | _fill_ | _fill_ | Composite + INCLUDE | Index-Only Scan | _fill_ | _fill_x |
| Q2: High-risk / failed alerts (30d) | Seq Scan | _fill_ | _fill_ | Partial Composite | Index Scan | _fill_ | _fill_x |
| Q3: Vendor history + findings | Seq Scan | _fill_ | _fill_ | FK Composite | Index Scan | _fill_ | _fill_x |
| Q4: JSONB `pep_match: true` | Seq Scan | _fill_ | _fill_ | GIN (`jsonb_path_ops`) | Bitmap Index Scan | _fill_ | _fill_x |
| Q5: Vendor name search | Seq Scan (`ILIKE`) | _fill_ | _fill_ | GIN (`tsvector`) | Bitmap Index Scan | _fill_ | _fill_x |

## 3. Bulk Load Benchmark (Day 17, 100k Rows)
| Method | Rows | Elapsed (s) | Throughput (rows/sec) |
|---|---:|---:|---:|
| Single-row `INSERT` (auto-commit) | 2,000 (extrapolated) | _fill_ | _fill_ |
| Batched `executemany` (1 tx) | 100,000 | _fill_ | _fill_ |
| PostgreSQL `COPY FROM STDIN` | 100,000 | _fill_ | _fill_ |

## 4. Partition Pruning Benchmark (Day 18, 500k `audit_logs`)
| Table | Query | Partitions Scanned | Execution Time (ms) | Buffers Read/Hit |
|---|---|---|---:|---:|
| Unpartitioned `audit_logs` | Single month (`2026-06`) | 1 (full table) | _fill_ | _fill_ |
| Partitioned `audit_logs_part` | Single month (`2026-06`) | 1 of 12 | _fill_ | _fill_ |
