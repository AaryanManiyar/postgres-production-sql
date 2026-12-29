# January 2027 — PostgreSQL & Production SQL Mastery Project

> **Goal:** Close the SQL gap from "working knowledge" to **95%+ production mastery** across 20 focused study days (**Jan 1 – Jan 30, 2027**, routing around Didi's Wedding Jan 19–25).
> **Domain:** A realistic **B2B SaaS Vendor Onboarding & Compliance Screening Platform** (`sql_project` database) — directly mirroring enterprise TPRM, third-party API webhooks (Dow Jones / D&B / Sayari), and SLA analytics.

---

## 1. Local Database Setup (PostgreSQL 18)

You already have **PostgreSQL Server 18** installed and running locally on Windows (`postgresql-x64-18`, port `5432`).

### Clean Reset (Keep ONLY `sql_project`)
Run the included PowerShell script to safely list and drop all extra user databases on your local PostgreSQL 18 server and create a single clean database named **`sql_project`**:

```powershell
cd "e:\VisionBoard\SQL Project"
.\setup_clean_postgres.ps1
```

> **Note:** PostgreSQL always keeps its built-in system templates (`postgres`, `template0`, `template1`) internally so the server can run. All other user databases will be dropped after you type `YES`, leaving **`sql_project`** as your single project database.

### Connect via CLI (`psql`) or GUI (pgAdmin / DBeaver)
- **Host:** `localhost`
- **Port:** `5432`
- **Database:** `sql_project`
- **User:** `postgres`
- **CLI quick-connect:**
  ```powershell
  & "C:\Program Files\PostgreSQL\18\bin\psql.exe" -U postgres -d sql_project
  ```

---

## 2. Recommended Folder Layout (As You Build Each Day)

```text
SQL Project/
├── README.md                          # Master overview & schedule (this file)
├── WEEK_1_SCHEMA_AND_CORE_SQL.md      # Days 1–6  (Jan 1 – Jan 7)
├── WEEK_2_CTES_WINDOWS_JSONB.md       # Days 7–12 (Jan 8 – Jan 14)
├── WEEK_3_INDEXING_ACID_TUNING.md     # Days 13–20 (Jan 15 – Jan 30)
├── benchmarks.md                      # Before/after EXPLAIN ANALYZE timings log
├── setup_clean_postgres.ps1           # Resets local Postgres 18 -> only `sql_project`
├── sql/                               # Your daily .sql files (01_schema.sql, 03_joins.sql, ...)
├── scripts/                           # Your Python data seeders & COPY benchmarks
└── notes/                             # Your cheat sheets & interview Q&A notes
```

---

## 3. Core 5-Table Domain Architecture (Design on Day 1)

Every query, index, JSONB lab, and partition this month builds on these 5 real-world tables:

1. **`tenants`** — Enterprise customer accounts (`id`, `name`, `plan_tier`, `region`, `created_at`)
2. **`vendors`** — Suppliers onboarded per tenant (`id`, `tenant_id`, `parent_vendor_id` for corporate ownership trees, `legal_name`, `country_code`, `risk_tier`, `status`, `created_at`)
3. **`screenings`** — Compliance/API screening runs (`id`, `tenant_id`, `vendor_id`, `provider` e.g. `dow_jones`/`dnb`/`sayari`, `status`, `risk_score`, `started_at`, `completed_at`, `raw_payload JSONB`)
4. **`screening_findings`** — Individual sanction/adverse-media hits per screening (`id`, `screening_id`, `tenant_id`, `category`, `severity`, `confidence`, `resolved`, `created_at`)
5. **`audit_logs`** — High-volume event & webhook log (`id`, `tenant_id`, `entity_type`, `entity_id`, `action`, `actor`, `metadata JSONB`, `created_at`) — later range-partitioned by month on Day 18!

---

## 4. Complete 20-Day January 2027 Execution Schedule

| Day | Date | Weekday | Guide File | Core Topic & Deliverable |
|---:|---|---|---|---|
| 1 | Jan 1 | Fri | [Week 1](WEEK_1_SCHEMA_AND_CORE_SQL.md#day-1--jan-1-fri) | Postgres types, constraints & 5-table `sql/01_schema.sql` |
| 2 | Jan 2 | Sat | [Week 1](WEEK_1_SCHEMA_AND_CORE_SQL.md#day-2--jan-2-sat) | Normalization vs denormalization + `scripts/seed_data.py` (50k rows) |
| — | Jan 3 | Sun | Rest Day | Rest / light German review |
| 3 | Jan 4 | Mon | [Week 1](WEEK_1_SCHEMA_AND_CORE_SQL.md#day-3--jan-4-mon) | JOINs, LATERAL & NOT EXISTS anti-joins (`sql/03_joins.sql`) |
| 4 | Jan 5 | Tue | [Week 1](WEEK_1_SCHEMA_AND_CORE_SQL.md#day-4--jan-5-tue) | GROUP BY, FILTER, ROLLUP & CUBE (`sql/04_aggregations.sql`) |
| 5 | Jan 6 | Wed | [Week 1](WEEK_1_SCHEMA_AND_CORE_SQL.md#day-5--jan-6-wed) | NULLs, CASE WHEN & business-day SLA queries (`sql/05_sla_dates.sql`) |
| 6 | Jan 7 | Thu | [Week 1](WEEK_1_SCHEMA_AND_CORE_SQL.md#day-6--jan-7-thu) | Weekly Consolidation: 6 timed DataLemur/StrataScratch SQL drills |
| 7 | Jan 8 | Fri | [Week 2](WEEK_2_CTES_WINDOWS_JSONB.md#day-7--jan-8-fri) | Subqueries vs CTEs & pipeline refactoring (`sql/07_ctes.sql`) |
| 8 | Jan 9 | Sat | [Week 2](WEEK_2_CTES_WINDOWS_JSONB.md#day-8--jan-9-sat) | Recursive CTEs: 4-level UBO corporate tree (`sql/08_recursive_ubo.sql`) |
| — | Jan 10 | Sun | Rest Day | Rest |
| 9 | Jan 11 | Mon | [Week 2](WEEK_2_CTES_WINDOWS_JSONB.md#day-9--jan-11-mon) | Window Functions Pt 1: dedup & latest score (`sql/09_windows_rank.sql`) |
| 10 | Jan 12 | Tue | [Week 2](WEEK_2_CTES_WINDOWS_JSONB.md#day-10--jan-12-tue) | Window Functions Pt 2: rolling 7d failure & sessions (`sql/10_windows_frames.sql`) |
| 11 | Jan 13 | Wed | [Week 2](WEEK_2_CTES_WINDOWS_JSONB.md#day-11--jan-13-wed) | JSONB payloads & nested sanction extraction (`sql/11_jsonb.sql`) |
| 12 | Jan 14 | Thu | [Week 2](WEEK_2_CTES_WINDOWS_JSONB.md#day-12--jan-14-thu) | Weekly Consolidation: 6 Medium/Hard window drills + Cheat Sheet |
| 13 | Jan 15 | Fri | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-13--jan-15-fri) | Scale to 500k rows + `EXPLAIN (ANALYZE, BUFFERS)` baseline |
| 14 | Jan 16 | Sat | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-14--jan-16-sat) | B-Tree composite & covering (`INCLUDE`) indexes — 10x+ speedup |
| — | Jan 17 | Sun | Rest Day | Rest |
| 15 | Jan 18 | Mon | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-15--jan-18-mon) | Partial, Expression, GIN (JSONB) & Full-Text Search (`tsvector`) |
| — | Jan 19–25 | Tue–Mon | **Blocked** | 🏖️ **Didi's Wedding** (automatically shifted) |
| 16 | Jan 26 | Tue | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-16--jan-26-tue) | ACID, MVCC, Isolation Levels & 2-terminal Deadlock Lab |
| 17 | Jan 27 | Wed | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-17--jan-27-wed) | `ON CONFLICT`, 100k `INSERT` vs `COPY` benchmark & Materialized Views |
| 18 | Jan 28 | Thu | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-18--jan-28-thu) | Monthly `RANGE` Partitioning on `audit_logs`, PgBouncer & VACUUM |
| 19 | Jan 29 | Fri | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-19--jan-29-fri) | Alembic Migrations & Zero-Downtime Expand-and-Contract |
| 20 | Jan 30 | Sat | [Week 3](WEEK_3_INDEXING_ACID_TUNING.md#day-20--jan-30-sat) | Top 20 SQL Interview Q&A + Publish Benchmark Repo to GitHub |

---

## 5. Golden Rules for Maximum Learning (~3h Tech/Day)
> ⚠️ **Important Reset Warning (`day1_setup_and_seed.py` & `01_schema.sql`):**
> Re-running `python scripts\day1_setup_and_seed.py` executes `DROP TABLE ... CASCADE` via `sql/01_schema.sql` and resets all 5 tables back to a clean Day 1 state (exact same 1,000 rows, zero duplicates). **Do NOT re-run it after Day 13** unless you intentionally want to wipe your custom indexes (Days 14–15), Materialized Views (Day 17), partitions (Day 18), or Alembic migrations (Day 19)!

1. **Write every query yourself first** — don't paste generated SQL without running it, breaking it, and reading `EXPLAIN (ANALYZE, BUFFERS)`.
2. **Always log real numbers** in `benchmarks.md` — recruiters love seeing *"Cut query latency from 420ms (Seq Scan) to 4.2ms (Index-Only Scan)"*.
3. **Commit daily** — by Jan 30 you will have a clean, verifiable PostgreSQL Engineering portfolio repo.
