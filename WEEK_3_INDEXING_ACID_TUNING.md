# Week 3: Indexing, EXPLAIN ANALYZE, ACID/MVCC, Partitioning & Alembic (Days 13–20)

**Dates:** Jan 15 – Jan 30, 2027 *(Rest Day Jan 17 • **Didi's Wedding Blocked Jan 19–25**)*
**Database:** `sql_project` (local PostgreSQL 18)

> ⚠️ **Reminder Before Week 3:** Do **not** re-run `scripts/day1_setup_and_seed.py` during Week 3 — it executes `DROP TABLE ... CASCADE` and would wipe your 500k rows, B-Tree/GIN indexes (Days 14–15), Materialized Views (Day 17), partitions (Day 18), and Alembic migrations (Day 19). Use your Day 2 scaling seeder or `ON CONFLICT` upserts instead.

---

## Day 13 — Jan 15 (Fri)
**📖 Learn:** Reading `EXPLAIN (ANALYZE, BUFFERS)` — Seq Scan, Index Scan, Index-Only Scan, Bitmap Heap Scan, Nested Loop vs Hash Join vs Merge Join, Shared Hits vs Reads.
**🛠️ Execute:** Scale `screenings` to **500k rows**, run `EXPLAIN (ANALYZE, BUFFERS)` on 5 slow queries & record baseline latency.

### Step-by-Step Execution (`sql/13_explain_baseline.sql`)
1. Run `scripts/seed_data.py --scale 500000` (extend your Day 2 script to accept `--scale` and use fast `COPY` or batch inserts so `screenings` has **500,000 rows** and `audit_logs` has **500,000 rows**).
2. Run `VACUUM ANALYZE;` so Postgres planner statistics are accurate.
3. Write 5 realistic API queries in `sql/13_explain_baseline.sql` **before adding secondary indexes**:
   - **Q1 (Tenant Dashboard):** Latest 25 completed screenings for `tenant_id = 5` ordered by `started_at DESC`.
   - **Q2 (High-Risk Alert Queue):** Failed or high-risk (`risk_score >= 80`) screenings for `tenant_id = 5` in the last 30 days.
   - **Q3 (Vendor History):** All screenings + findings count for a specific `vendor_id`.
   - **Q4 (JSONB Sanction Filter):** All screenings where `raw_payload @> '{"pep_match": true}'`.
   - **Q5 (Vendor Search):** Case-insensitive search for vendors matching `'gmbh'` or `'logistics'`.
4. Run `EXPLAIN (ANALYZE, BUFFERS)` on all 5 and record **Execution Time (ms)**, **Scan Type**, and **Buffers** in `benchmarks.md`.

### ✅ Done When
- `benchmarks.md` has all 5 baseline plans recorded (most should be slow `Seq Scan`s taking 100–600ms!).

---

## Day 14 — Jan 16 (Sat)
**📖 Learn:** B-Tree internals, composite index column order (**Equality → Range → Sort**), covering indexes (`INCLUDE`), and sargability (why `DATE(started_at) = ...` kills indexes).
**🛠️ Execute:** Add targeted composite & covering indexes and verify **10x+ speedup** in `EXPLAIN`.

### Step-by-Step Execution (`sql/14_btree_indexes.sql`)
1. Create targeted composite B-Tree indexes for Q1, Q2, and Q3:
   - e.g. `CREATE INDEX idx_screenings_tenant_status_started ON screenings (tenant_id, status, started_at DESC) INCLUDE (vendor_id, risk_score);`
2. Run `VACUUM ANALYZE screenings;` so the visibility map is fresh.
3. Re-run `EXPLAIN (ANALYZE, BUFFERS)` on Q1–Q3 and verify **`Index Only Scan`** (`Heap Fetches: 0`) and **10x–50x faster** execution!
4. **Anti-pattern demo:** Rewrite Q1 using `WHERE EXTRACT(YEAR FROM started_at) = 2026` — prove it drops back to Seq Scan — then rewrite as a sargable range `started_at >= '2026-01-01' AND started_at < '2027-01-01'` to restore Index Scan.
5. Log all after-timings in `benchmarks.md`!

### 📚 Resources
- [Use The Index, Luke! (Must-Read Free Book)](https://use-the-index-luke.com/)
- [Hussein Nasser — PostgreSQL Indexing Internals (YouTube)](https://www.youtube.com/results?search_query=Hussein+Nasser+PostgreSQL+indexing+MVCC+internals)

---

## Day 15 — Jan 18 (Mon)
**📖 Learn:** Partial indexes (`WHERE ...`), Expression indexes (`LOWER(legal_name)`), GIN indexes (`jsonb_path_ops` vs default) & Full-Text Search (`tsvector` + `to_tsquery`).
**🛠️ Execute:** Add a GIN index on JSONB payloads + full-text vendor search & benchmark before/after.

### Step-by-Step Execution (`sql/15_gin_partial_fts.sql`)
1. **Partial Index:** Create an index ONLY for active alert rows (`WHERE status = 'failed' OR risk_score >= 80`). Compare its MB size (`pg_relation_size`) vs a full-table index — notice 80–90% space savings!
2. **GIN Index for JSONB (Q4):** Add `CREATE INDEX idx_screenings_payload_gin ON screenings USING GIN (raw_payload jsonb_path_ops);` and re-benchmark Q4 in `benchmarks.md`.
3. **Full-Text Search (Q5):** Add a generated `search_tsv tsvector GENERATED ALWAYS AS (to_tsvector('english', legal_name || ' ' || country_code)) STORED` column + GIN index on `vendors`, and benchmark `@@ plainto_tsquery('english', 'logistics')` vs `ILIKE '%logistics%'`!

### ✅ Done When
- Q4 & Q5 show dramatic speedups in `benchmarks.md` and you know when to choose Partial vs GIN vs B-Tree.

---

### 🏖️ Jan 19 – Jan 25: Didi's Wedding (Enjoy — Schedule Resumes Jan 26!)

---

## Day 16 — Jan 26 (Tue)
**📖 Learn:** ACID, MVCC (`xmin`/`xmax` tuple versions), Transaction Isolation Levels (`Read Committed`, `Repeatable Read`, `Serializable`), row locks & deadlocks.
**🛠️ Execute:** Open **2 `psql` terminals** side-by-side to reproduce isolation anomalies & deadlocks, then fix with `SELECT ... FOR UPDATE`.

### Step-by-Step Execution (`sql/16_mvcc_locks_lab.sql`)
Open **Terminal A** and **Terminal B** both connected to `sql_project`:
1. **Non-Repeatable Read demo:** In `READ COMMITTED`, read a vendor's `risk_tier` in Terminal A, update & commit it in Terminal B, re-read in Terminal A (value changed!). Repeat in `REPEATABLE READ` (snapshot stays consistent!).
2. **Lost Update fix:** Simulate two workers incrementing a counter/updating the same screening concurrently. Fix it using `SELECT ... FROM screenings WHERE id = 1 FOR UPDATE;` (and test `FOR UPDATE SKIP LOCKED` — the gold-standard SQL job-queue pattern!).
3. **Deadlock reproduction:**
   - Terminal A: `BEGIN; UPDATE vendors SET status='active' WHERE id = 1;`
   - Terminal B: `BEGIN; UPDATE vendors SET status='active' WHERE id = 2;`
   - Terminal A: `UPDATE vendors SET status='active' WHERE id = 2;` (blocks!)
   - Terminal B: `UPDATE vendors SET status='active' WHERE id = 1;` → Watch Postgres detect & abort with `ERROR: deadlock detected`!
   - Fix rule: **Always lock rows in consistent ascending ID order!**

### ✅ Done When
- You've reproduced all 3 live in 2 terminals and written `notes/mvcc_locking_notes.md`.

---

## Day 17 — Jan 27 (Wed)
**📖 Learn:** Upserts (`INSERT ... ON CONFLICT DO UPDATE`), bulk `COPY` loading, Views vs Materialized Views & `REFRESH MATERIALIZED VIEW CONCURRENTLY`.
**🛠️ Execute:** Benchmark single `INSERT`s vs batch `COPY` for 100k rows & build a refreshed dashboard MatView.

### Step-by-Step Execution (`scripts/bench_copy_vs_insert.py` + `sql/17_matviews.sql`)
1. Benchmark inserting **100,000 rows** into a staging table using 3 methods:
   - Row-by-row `INSERT` (1 commit per row — test 2k rows and extrapolate so you don't wait 5 min!)
   - Batched `executemany` / multi-row `INSERT` in 1 transaction
   - PostgreSQL `COPY ... FROM STDIN` via `psycopg` `cursor.copy()`
2. Record exact rows/sec for all 3 in `benchmarks.md` (`COPY` is usually **20x–100x faster**!).
3. Write an idempotent upsert (`ON CONFLICT (tenant_id, legal_name) DO UPDATE SET risk_tier = EXCLUDED.risk_tier`).
4. Create `mv_tenant_monthly_risk` Materialized View + a `UNIQUE INDEX` on `(tenant_id, month)` so `REFRESH MATERIALIZED VIEW CONCURRENTLY mv_tenant_monthly_risk;` works without blocking readers!

---

## Day 18 — Jan 28 (Thu)
**📖 Learn:** Declarative Table Partitioning (`RANGE` / `LIST`), Partition Pruning, Connection Pooling (`PgBouncer` transaction vs session mode) & `VACUUM` / table bloat.
**🛠️ Execute:** Partition `audit_logs` by month & verify partition pruning in `EXPLAIN`.

### Step-by-Step Execution (`sql/18_partitioning.sql`)
1. Create a partitioned table `audit_logs_part (...) PARTITION BY RANGE (created_at);`.
2. Create monthly partitions for `2026-01` through `2026-12` + a `DEFAULT` partition.
3. Copy your 500k `audit_logs` rows into `audit_logs_part` and run `VACUUM ANALYZE audit_logs_part;`.
4. Query a single month (`WHERE created_at >= '2026-06-01' AND created_at < '2026-07-01'`) with `EXPLAIN (ANALYZE, BUFFERS)` and verify **11 of 12 partitions are pruned** (`Subplans Removed` / only 1 child table scanned!).
5. Inspect dead tuples & autovacuum stats via `pg_stat_user_tables`.

---

## Day 19 — Jan 29 (Fri)
**📖 Learn:** Schema migrations with **Alembic** & **Zero-Downtime Migration Patterns** (Expand-and-Contract, `CREATE INDEX CONCURRENTLY`, avoiding `ACCESS EXCLUSIVE` table locks!).
**🛠️ Execute:** Set up Alembic migrations, add a column safely & test `upgrade` / `downgrade` rollback.

### Step-by-Step Execution
1. Install & initialize Alembic (`pip install alembic`, `alembic init alembic`), pointing `sqlalchemy.url` to `postgresql+psycopg://postgres:<pw>@localhost:5432/sql_project`.
2. Create Migration #1: safely add nullable `compliance_notes TEXT` and a `CREATE INDEX CONCURRENTLY` (using `op.get_context().autocommit_block()`!).
3. Run `alembic upgrade head`, inspect `\d vendors`, then test rollback with `alembic downgrade -1` and re-apply `alembic upgrade head`.
4. Document the **Expand-and-Contract** 3-deploy strategy for renaming a live column with zero API downtime in `notes/zero_downtime_migrations.md`.

---

## Day 20 — Jan 30 (Sat)
**📖 Learn:** Phase 1 Review — Top 20 PostgreSQL & SQL Interview Questions (covering internals, indexing, locks, CTEs, windows, partitioning, zero-downtime migrations).
**🛠️ Execute:** Publish your **PostgreSQL Benchmark & Query Tuning** repo on GitHub with before/after `EXPLAIN` screenshots!

### Final Phase 1 Checklist
- [ ] Clean GitHub repo (`postgres-compliance-sql-mastery`) containing `sql/`, `scripts/`, `alembic/`, `benchmarks.md`, and `notes/`.
- [ ] Top-of-README summary table showing your real **before vs after latency speedups** (Days 13–18).
- [ ] Practice answering 10 SQL internals questions out loud without notes (e.g., *"Why did Postgres ignore my composite index?"*, *"How does MVCC work?"*, *"How would you migrate a 100M-row table with zero downtime?"*).
