# Week 1: Relational Core, Schema Design & Analytical SQL (Days 1–6)

**Dates:** Jan 1 – Jan 7, 2027 (Sunday Jan 3 is Rest Day)
**Database:** `sql_project` (local PostgreSQL 18)

---

## Day 1 — Jan 1 (Fri)
**📖 Learn:** Postgres architecture, data types (`UUID`, `TIMESTAMPTZ`, `NUMERIC`, `TEXT`) & constraints (`PK`, `FK`, `UNIQUE`, `CHECK`, `NOT NULL`).
**🛠️ Execute:** Spin up local Postgres (`sql_project`) & design a 5-table SaaS Vendor/Compliance schema with FKs & CHECKs.

### What to Check & Understand
- Why `TIMESTAMPTZ` is mandatory for global SaaS (India / EU / US clients) instead of naive `TIMESTAMP`.
- Why `NUMERIC(10,2)` beats `FLOAT`/`DOUBLE PRECISION` for financial values & risk scores.
- `BIGINT GENERATED ALWAYS AS IDENTITY` vs `UUID` (`gen_random_uuid()`) primary keys.
- `ON DELETE RESTRICT` vs `ON DELETE CASCADE` vs `ON DELETE SET NULL`.

### Step-by-Step Execution (`sql/01_schema.sql`)
1. Run `.\setup_clean_postgres.ps1` so `sql_project` is your clean local DB.
2. Create `sql/01_schema.sql` defining 5 tables:
   - `tenants` (`id`, `name`, `plan_tier` CHECK IN `('starter','growth','enterprise')`, `region`, `created_at`)
   - `vendors` (`id`, `tenant_id` FK, `parent_vendor_id` self-FK nullable, `legal_name`, `country_code CHAR(2)`, `risk_tier` CHECK IN `('low','medium','high','critical')`, `status` CHECK IN `('pending','active','suspended','offboarded')`, `created_at`, `UNIQUE(tenant_id, legal_name)`)
   - `screenings` (`id`, `tenant_id` FK, `vendor_id` FK, `provider` CHECK IN `('dow_jones','dnb','sayari','clearbit')`, `status` CHECK IN `('queued','running','completed','failed')`, `risk_score NUMERIC(5,2)` CHECK `0..100`, `started_at`, `completed_at`, `raw_payload JSONB`, CHECK `completed_at IS NULL OR completed_at >= started_at`)
   - `screening_findings` (`id`, `screening_id` FK, `tenant_id` FK, `category`, `severity` CHECK `1..5`, `confidence NUMERIC(4,3)` CHECK `0..1`, `resolved BOOLEAN DEFAULT FALSE`, `created_at`)
   - `audit_logs` (`id`, `tenant_id`, `entity_type`, `entity_id`, `action`, `actor`, `metadata JSONB`, `created_at`)
3. Run it: `psql -U postgres -d sql_project -f sql/01_schema.sql`.
4. **Negative tests:** Try inserting a `risk_score = 150`, a `completed_at < started_at`, and a `vendor` pointing to a non-existent `tenant_id`. Verify Postgres rejects all 3!

### ✅ Done When
- `\dt` in `psql` shows all 5 tables cleanly and all 3 invalid-data test inserts fail with constraint errors.

### 📚 Resources
- [PostgreSQL Official Data Types & Constraints](https://www.postgresql.org/docs/current/ddl-constraints.html)
- [PostgreSQL Exercises (Interactive)](https://pgexercises.com/)
- [freeCodeCamp PostgreSQL Full Course (YouTube)](https://www.youtube.com/results?search_query=freeCodeCamp+PostgreSQL+full+course)

---

## Day 2 — Jan 2 (Sat)
**📖 Learn:** Normalization (1NF, 2NF, 3NF) vs deliberate denormalization for read-heavy APIs.
**🛠️ Execute:** Seed 50k synthetic vendor/screening rows via Python script & inspect table sizes.

### What to Check & Understand
- Update/insert/delete anomalies caused by unnormalized tables.
- When denormalization is justified (e.g., caching `latest_risk_score` on `vendors` or storing `tenant_id` on `screening_findings` for fast multi-tenant isolation without extra joins).
- How Postgres stores rows on 8KB pages and how `pg_size_pretty(pg_total_relation_size(...))` works.

### Step-by-Step Execution (`scripts/seed_data.py`)
1. Write `scripts/seed_data.py` using `psycopg` (already installed in your Python environment!) to insert:
   - `20` tenants (mix of EU/IN/US regions & plan tiers)
   - `2,000` vendors (include ~400 with `parent_vendor_id` forming 3–4 level parent-subsidiary trees for Day 8!)
   - `50,000` screenings across the last 24 months (include ~10% `failed`, ~5% `queued`, realistic `started_at`/`completed_at` durations, and realistic JSONB `raw_payload` with sanction hits/country/match_score for Day 11!)
   - `25,000` `screening_findings` linked to high-risk screenings
   - `50,000` `audit_logs` rows
2. Run the script and verify row counts with `SELECT` across all 5 tables.
3. Run a table-size inspection query (`pg_total_relation_size`, `pg_relation_size`, `pg_indexes_size`) and log baseline sizes in `benchmarks.md`.

### ✅ Done When
- `sql_project` contains 125k+ total realistic rows and you can re-seed cleanly from scratch in <15 seconds.

---

## Day 3 — Jan 4 (Mon)
**📖 Learn:** JOIN semantics (`INNER`, `LEFT`, `FULL`, `CROSS`, `LATERAL`) & anti-joins (`NOT EXISTS` vs `LEFT JOIN ... IS NULL` vs why `NOT IN` breaks on `NULL`).
**🛠️ Execute:** Write 8 multi-table vendor compliance queries & eliminate NULL trap bugs.

### Step-by-Step Execution (`sql/03_joins.sql`)
Write and verify these 8 queries:
1. Active vendors with their tenant name & region (`INNER JOIN`).
2. All vendors and their count of completed screenings, **including vendors with 0 screenings** (`LEFT JOIN` — watch where you put `s.status = 'completed'`! Put it in `ON`, NOT `WHERE`, and prove why!).
3. **Anti-join:** Find all `active` vendors that have **never** been screened by `dow_jones` using `NOT EXISTS`.
4. **NULL trap demo:** Intentionally write a `NOT IN (SELECT parent_vendor_id FROM vendors)` query, observe it returning **0 rows**, then fix it with `NOT EXISTS`.
5. **Cross-tenant bug check:** Verify every `screening.tenant_id = vendor.tenant_id` (find any mismatched rows).
6. **`LATERAL` join:** For every vendor in tenant #1, fetch their **single most recent** screening (`JOIN LATERAL (... ORDER BY started_at DESC LIMIT 1)`).
7. Vendors who have unresolved `severity >= 4` findings across multiple providers (`dow_jones` AND `sayari`).
8. `FULL OUTER JOIN` comparing vendors screened in Q1 vs Q2 to find newly added vs dropped suppliers.

### ✅ Done When
- All 8 queries run cleanly in `sql/03_joins.sql` with comments explaining the `LEFT JOIN` filter pitfall and the `NOT IN` NULL trap.

---

## Day 4 — Jan 5 (Tue)
**📖 Learn:** `GROUP BY`, `HAVING`, Postgres `FILTER (WHERE ...)`, `GROUPING SETS`, `ROLLUP` & `CUBE`.
**🛠️ Execute:** Build an executive risk-summary SQL report grouped by country, tier & status.

### Step-by-Step Execution (`sql/04_aggregations.sql`)
1. Write a single-pass report using `COUNT(*) FILTER (WHERE ...)` showing per tenant: total screenings, completed count, failed count, failure rate %, and avg risk score.
2. Find tenants with >100 failed screenings AND average risk score > 60 (`HAVING`).
3. Build a multi-level executive report with `GROUP BY ROLLUP(region, risk_tier)` showing subtotals per region + grand total, using `GROUPING()` to label subtotal rows `'ALL TIERS'` cleanly.
4. Build a `GROUPING SETS` query summarizing findings by `(provider, severity)` and `(country_code)` in one scan.

### ✅ Done When
- `sql/04_aggregations.sql` produces clean executive summary tables with zero `NULL`-labeled subtotal confusion.

---

## Day 5 — Jan 6 (Wed)
**📖 Learn:** `NULL` handling (`COALESCE`, `NULLIF`, `IS DISTINCT FROM`), `CASE WHEN`, `date_trunc`, `INTERVAL`, and `generate_series`.
**🛠️ Execute:** Write SLA turnaround-time queries calculating business-day onboarding delays.

### Step-by-Step Execution (`sql/05_sla_dates.sql`)
1. Compute screening turnaround duration (`completed_at - started_at`) and bucket into `CASE WHEN`: `< 1h (Fast)`, `1–24h (Normal)`, `> 24h (SLA Breach)`, `Incomplete`.
2. Safe division: calculate `failed / total` using `NULLIF(COUNT(*), 0)` so zero-row groups never throw division-by-zero errors.
3. Monthly screening volume time-series using `generate_series` + `LEFT JOIN` so months with **0 screenings** still appear with `0` instead of disappearing!
4. Calculate **business-day turnaround** (excluding Saturdays & Sundays using `generate_series` and `EXTRACT(ISODOW FROM d) < 6`) for completed screenings.

### ✅ Done When
- `sql/05_sla_dates.sql` handles zero-division, missing calendar months, and weekend exclusions cleanly.

---

## Day 6 — Jan 7 (Thu)
**📖 Learn:** Weekly Consolidation — SQL readability, formatting & avoiding common anti-patterns (`SELECT *`, implicit casts, functions on indexed columns).
**🛠️ Execute:** Solve 6 timed SQL Easy/Medium problems on DataLemur/StrataScratch & push solutions to GitHub.

### Step-by-Step Execution
1. Set a 60-minute timer and solve **6 SQL problems** on [DataLemur](https://datalemur.com/questions) or [StrataScratch](https://www.stratascratch.com/) (focus on JOINs, GROUP BY, HAVING, CASE, and dates).
2. Save your clean solutions + 1-line lesson learned per problem into `notes/week1_drills.md`.
3. Commit Week 1 (`sql/01..05`, `scripts/seed_data.py`, `notes/week1_drills.md`) to GitHub!
