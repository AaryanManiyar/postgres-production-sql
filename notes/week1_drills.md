# Week 1 SQL Drills & Consolidation Notes (Day 6 — Jan 2, 2027)

**Target:** Solve 6+ timed SQL problems on DataLemur/StrataScratch & document clean PostgreSQL solutions + lessons learned.
**Completed:** **8 / 6 DataLemur SQL Problems Solved** (logged in VisionBoard **🧮 SQL Lab** on `2026-12-29`).

---

## Solved DataLemur SQL Problems (8/8)

### 1. Twitter — Histogram of Tweets (`Easy`)
- **Pattern:** CTEs & Double Aggregation (`GROUP BY` twice)
- **Clean PostgreSQL Solution:**
```sql
WITH user_tweets AS (
    SELECT user_id, COUNT(*) AS tweet_bucket
    FROM tweets
    WHERE tweet_date >= TIMESTAMP '2022-01-01 00:00:00'
      AND tweet_date <  TIMESTAMP '2023-01-01 00:00:00'
    GROUP BY user_id
)
SELECT tweet_bucket, COUNT(user_id) AS users_num
FROM user_tweets
GROUP BY tweet_bucket
ORDER BY tweet_bucket;
```
- **Lesson Learned:** Never try to nest `COUNT(COUNT(*))` — compute per-user counts in a CTE first, then group by the bucket; use half-open `[start, end)` ranges instead of `EXTRACT(YEAR ...)`.

---

### 2. LinkedIn — Data Science Skills (`Easy`)
- **Pattern:** `WHERE IN (...)` + `GROUP BY` + `HAVING COUNT(DISTINCT ...) = N`
- **Clean PostgreSQL Solution:**
```sql
SELECT candidate_id
FROM candidates
WHERE skill IN ('Python', 'Tableau', 'PostgreSQL')
GROUP BY candidate_id
HAVING COUNT(DISTINCT skill) = 3
ORDER BY candidate_id ASC;
```
- **Lesson Learned:** `COUNT(DISTINCT skill) = 3` guarantees the candidate has **all 3** required skills even if duplicate rows exist.

---

### 3. Facebook — Page With No Likes (`Easy`)
- **Pattern:** Anti-Join (`NOT EXISTS` / `LEFT JOIN ... IS NULL`)
- **Clean PostgreSQL Solution:**
```sql
SELECT p.page_id
FROM pages AS p
WHERE NOT EXISTS (
    SELECT 1
    FROM page_likes AS pl
    WHERE pl.page_id = p.page_id
)
ORDER BY p.page_id ASC;
```
- **Lesson Learned:** Prefer `NOT EXISTS` over `NOT IN` so any `NULL` in `page_likes.page_id` can never silently turn the result into 0 rows (Day 3 NULL trap!).

---

### 4. Tesla — Unfinished Parts (`Easy`)
- **Pattern:** `IS NULL` filtering
- **Clean PostgreSQL Solution:**
```sql
SELECT part, assembly_step
FROM parts_assembly
WHERE finish_date IS NULL;
```
- **Lesson Learned:** Always use `IS NULL` / `IS NOT NULL` — `finish_date = NULL` always evaluates to `UNKNOWN` in SQL 3-valued logic.

---

### 5. NY Times — Laptop vs. Mobile Viewership (`Easy`)
- **Pattern:** Conditional Aggregation (`COUNT(*) FILTER (WHERE ...)`)
- **Clean PostgreSQL Solution:**
```sql
SELECT
    COUNT(*) FILTER (WHERE device_type = 'laptop')            AS laptop_views,
    COUNT(*) FILTER (WHERE device_type IN ('tablet', 'phone')) AS mobile_views
FROM viewership;
```
- **Lesson Learned:** PostgreSQL's `COUNT(*) FILTER (WHERE ...)` is cleaner and easier to read than `SUM(CASE WHEN ... THEN 1 ELSE 0 END)` and computes both columns in one scan.

---

### 6. Facebook — Average Post Hiatus (Part 1) (`Easy`)
- **Pattern:** Date/Time Math + `HAVING COUNT(*) >= 2`
- **Clean PostgreSQL Solution:**
```sql
SELECT
    user_id,
    (MAX(post_date)::date - MIN(post_date)::date) AS days_between
FROM posts
WHERE post_date >= TIMESTAMP '2021-01-01 00:00:00'
  AND post_date <  TIMESTAMP '2022-01-01 00:00:00'
GROUP BY user_id
HAVING COUNT(*) >= 2;
```
- **Lesson Learned:** Subtracting two `DATE` values in PostgreSQL returns an integer number of days directly (unlike subtracting `TIMESTAMP`s which returns an `INTERVAL`).

---

### 7. Microsoft — Teams Power Users (`Easy`)
- **Pattern:** Date Window + `GROUP BY` + Top-K (`ORDER BY ... LIMIT 2`)
- **Clean PostgreSQL Solution:**
```sql
SELECT
    sender_id,
    COUNT(message_id) AS message_count
FROM messages
WHERE sent_date >= TIMESTAMP '2022-08-01 00:00:00'
  AND sent_date <  TIMESTAMP '2022-09-01 00:00:00'
GROUP BY sender_id
ORDER BY message_count DESC
LIMIT 2;
```
- **Lesson Learned:** Always prefer half-open month ranges (`>= '2022-08-01' AND < '2022-09-01'`) so `2022-08-31 23:59:59` is never accidentally dropped.

---

### 8. LinkedIn — Duplicate Job Listings (`Easy`)
- **Pattern:** Deduplication via `GROUP BY` + `HAVING COUNT(*) > 1`
- **Clean PostgreSQL Solution:**
```sql
WITH dup_jobs AS (
    SELECT company_id
    FROM job_listings
    GROUP BY company_id, title, description
    HAVING COUNT(*) > 1
)
SELECT COUNT(DISTINCT company_id) AS duplicate_companies
FROM dup_jobs;
```
- **Lesson Learned:** Count `DISTINCT company_id` in the outer query so a company with 2 different duplicate job titles isn't double-counted.

---

## Week 1 Anti-Patterns Checklist (Always Check Before PR / Interview!)
1. **No `SELECT *` in production queries** — avoids fetching wide `JSONB`/TOAST blobs and breaking callers on schema changes.
2. **No functions on indexed filter columns** — use `started_at >= '2026-01-01' AND started_at < '2027-01-01'` instead of `EXTRACT(YEAR FROM started_at) = 2026`.
3. **Never put RIGHT-table filters in `WHERE` on a `LEFT JOIN`** — put them in `ON` so 0-match rows survive.
4. **Never use `NOT IN (subquery)` on nullable columns** — use `NOT EXISTS`.
5. **Always protect division with `NULLIF(denom, 0)`** and wrap nullable dashboard metrics with `COALESCE`.
6. **Use `GROUPING(col) = 1`** instead of `COALESCE` to distinguish `ROLLUP`/`CUBE` subtotal rows from real `NULL` values.
