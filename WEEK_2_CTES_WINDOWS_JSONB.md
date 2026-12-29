# Week 2: CTEs, Recursive Trees, Window Functions & JSONB (Days 7–12)

**Dates:** Jan 8 – Jan 14, 2027 (Sunday Jan 10 is Rest Day)
**Database:** `sql_project` (local PostgreSQL 18)

---

## Day 7 — Jan 8 (Fri)
**📖 Learn:** Subqueries vs CTEs (`WITH`, `MATERIALIZED` vs `NOT MATERIALIZED` in Postgres 12+) & correlated subquery performance traps.
**🛠️ Execute:** Refactor 3 nested subqueries into clean multi-step CTE pipelines.

### What to Check & Understand
- Why correlated subqueries in `SELECT` or `WHERE` often turn into O(N²) execution plans.
- How modern Postgres (12+) automatically inlines single-reference CTEs unless you explicitly write `WITH x AS MATERIALIZED (...)`.

### Step-by-Step Execution (`sql/07_ctes.sql`)
1. Write 3 intentionally messy nested/correlated queries:
   - Vendors whose latest risk score exceeds their country's average risk score.
   - Tenants whose monthly failure rate jumped >5% over their 6-month baseline.
   - Top 3 riskiest vendors per tenant with their unresolved high-severity finding counts.
2. Refactor all 3 into crystal-clear, staged CTE pipelines (`base_screenings → country_avgs → flagged_vendors`).
3. Compare `EXPLAIN ANALYZE` between the correlated subquery version and the CTE version.

### ✅ Done When
- `sql/07_ctes.sql` contains both before/after versions with execution timings noted in comments.

---

## Day 8 — Jan 9 (Sat)
**📖 Learn:** Recursive CTEs (`WITH RECURSIVE`) for org hierarchies, parent-subsidiary vendor trees & cycle prevention (`CYCLE` clause).
**🛠️ Execute:** Query a 4-level corporate ownership tree (UBO — Ultimate Beneficial Ownership screening) using `WITH RECURSIVE`.

### Step-by-Step Execution (`sql/08_recursive_ubo.sql`)
1. Write a `WITH RECURSIVE` query starting from root parent vendors (`parent_vendor_id IS NULL`) traversing all subsidiaries down to depth 4, outputting:
   - `root_vendor_id`, `vendor_id`, `legal_name`, `depth`, and `ownership_path` (e.g., `GlobalCorp > EuroSub > BerlinLogistics`).
2. **Risk Roll-Up:** Flag any root parent vendor if **any subsidiary at any depth** has `risk_tier = 'critical'` (this is a real enterprise TPRM compliance problem!).
3. **Cycle Guard:** Add Postgres's `CYCLE id SET is_cycle USING path` (or array path check `NOT (v.id = ANY(path))`) so a bad circular reference never causes an infinite loop.

### ✅ Done When
- `sql/08_recursive_ubo.sql` prints full ownership chains, rolls up subsidiary critical risks to parent vendors, and survives cycle testing.

---

## Day 9 — Jan 11 (Mon)
**📖 Learn:** Window Functions Part 1 — `ROW_NUMBER()`, `RANK()`, `DENSE_RANK()`, `NTILE()`, `PARTITION BY` & Postgres `DISTINCT ON`.
**🛠️ Execute:** Deduplicate webhook event logs & fetch latest risk score per vendor cleanly.

### What to Check & Understand
- Exact difference between `ROW_NUMBER` (1,2,3,4), `RANK` (1,2,2,4), and `DENSE_RANK` (1,2,2,3) on tied scores.
- Why `WHERE ROW_NUMBER() ...` is illegal (window functions run *after* `WHERE`/`GROUP BY`) — must wrap in CTE/subquery.
- When Postgres `DISTINCT ON (vendor_id) ... ORDER BY vendor_id, started_at DESC` beats `ROW_NUMBER()`.

### Step-by-Step Execution (`sql/09_windows_rank.sql`)
1. Insert 200 intentional duplicate rows into `audit_logs` (same `tenant_id`, `entity_id`, `action`, `created_at`).
2. Write a deduplication query using `ROW_NUMBER() OVER (PARTITION BY ... ORDER BY id)` to isolate duplicates cleanly.
3. Fetch the **latest completed screening** per vendor using (a) `ROW_NUMBER()` and (b) `DISTINCT ON`, then compare their `EXPLAIN ANALYZE` speeds!
4. Rank the Top 3 highest-risk vendors per tenant using `DENSE_RANK()` and bucket all vendors into risk quartiles (`NTILE(4)`).

### ✅ Done When
- `sql/09_windows_rank.sql` demonstrates deduplication, Top-N-per-group, quartiles, and `ROW_NUMBER` vs `DISTINCT ON` timing.

---

## Day 10 — Jan 12 (Tue)
**📖 Learn:** Window Functions Part 2 — `LAG()`, `LEAD()`, `FIRST_VALUE()`, `LAST_VALUE()` & custom window frames (`ROWS BETWEEN` vs `RANGE BETWEEN`).
**🛠️ Execute:** Compute 7-day rolling API failure rates, WoW growth & user session gaps.

### What to Check & Understand
- The classic `LAST_VALUE()` bug: default frame is `RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW` — you MUST specify `ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING`!
- `ROWS` (physical rows) vs `RANGE` (logical peer values / `INTERVAL '6 days' PRECEDING`).

### Step-by-Step Execution (`sql/10_windows_frames.sql`)
1. Compute a **7-day rolling API failure rate** per provider (`dow_jones`, `dnb`, `sayari`) using `RANGE BETWEEN INTERVAL '6 days' PRECEDING AND CURRENT ROW`.
2. Compute **Week-over-Week (WoW) screening volume growth %** per tenant using `LAG()`.
3. **Risk-Score Drift:** For each vendor, show previous screening score, current score, and delta (`score - LAG(score)`) — alert on jumps `>= +20`.
4. **Gaps & Islands (Interview Classic!):** Group consecutive `audit_logs` events per actor within 30 minutes into numbered "sessions" using `LAG()` + running `SUM()` of session-start flags.

### ✅ Done When
- All 4 analytical window queries run cleanly and you can explain the `ROWS` vs `RANGE` trap from memory.

---

## Day 11 — Jan 13 (Wed)
**📖 Learn:** PostgreSQL `JSONB` storage (binary vs `JSON`), operators (`->`, `->>`, `#>`, `@>`, `?`, `?&`), `jsonb_array_elements` & `jsonb_path_query`.
**🛠️ Execute:** Store raw Dow Jones / D&B webhook payloads in `JSONB` & extract nested sanction hits.

### Step-by-Step Execution (`sql/11_jsonb.sql`)
1. Ensure `screenings.raw_payload` contains rich nested JSON like:
   ```json
   {
     "provider_ref": "DJ-98123",
     "pep_match": true,
     "sanctions": [{"list": "EU_FSF", "score": 0.94}, {"list": "OFAC", "score": 0.88}],
     "jurisdictions": ["DE", "CY"]
   }
   ```
2. Query all screenings where `raw_payload @> '{"pep_match": true}'` (containment operator — indexable by GIN on Day 15!).
3. Unnest the `sanctions` JSON array using `CROSS JOIN LATERAL jsonb_array_elements(raw_payload->'sanctions')` to count hits per sanctions list (`EU_FSF`, `OFAC`, `UN`).
4. Use `jsonb_path_query` to find any screening with a sanction score `> 0.90`.
5. Update a nested key safely using `jsonb_set()` without rewriting unrelated fields.

### ✅ Done When
- `sql/11_jsonb.sql` extracts nested arrays, filters with `@>`, queries with JSONPath, and mutates JSONB cleanly.

---

## Day 12 — Jan 14 (Thu)
**📖 Learn:** Weekly Consolidation — Advanced analytical SQL patterns (Retention cohorts, Funnels, Top-N, Median/Percentiles with `PERCENTILE_CONT(0.95)`).
**🛠️ Execute:** Solve 6 timed SQL Medium/Hard window-function problems & write a cheat-sheet README.

### Step-by-Step Execution
1. Solve **6 timed Medium/Hard SQL problems** (window functions, cohorts, rolling averages, self-joins) on [DataLemur](https://datalemur.com/questions) / [StrataScratch](https://www.stratascratch.com/).
2. Write `notes/sql_patterns_cheatsheet.md` summarizing your go-to templates: Anti-Join, Dedup, Top-N-Per-Group, Gaps & Islands, Rolling 7d Window, Recursive Tree, and JSONB Containment.
3. Push Week 2 to GitHub!
