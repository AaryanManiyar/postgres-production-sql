r"""Day 3 Automated Verification Suite — JOIN Semantics, Anti-Joins & NULL Traps.

Run from inside `e:\VisionBoard\SQL Project`:
    pytest tests\test_day3_joins.py -v

Proves mathematically on your live 127k-row `sql_project` database that:
  1. LEFT JOIN filtering in `ON` preserves zero-match vendors, while `WHERE` drops them.
  2. `NOT IN` over a nullable column (`parent_vendor_id`) ALWAYS returns 0 rows (NULL trap),
     while `NOT EXISTS` returns the exact true leaf-vendor count.
  3. Zero cross-tenant leakage exists between `screenings.tenant_id` and `vendors.tenant_id`.
  4. `JOIN LATERAL (... ORDER BY started_at DESC LIMIT 1)` matches `MAX(started_at)` per vendor.
  5. `FULL OUTER JOIN` Q1 vs Q2 churn categories sum cleanly to the union of both quarters.
"""

from __future__ import annotations


def test_left_join_on_vs_where_pitfall(db_conn) -> None:
    """Prove `ON s.status = 'failed'` preserves all 2,000 vendors while `WHERE` silently drops 0-count rows."""
    total_vendors = db_conn.execute("SELECT COUNT(*) AS c FROM vendors").fetchone()["c"]  # Baseline vendor count

    # Correct LEFT JOIN: right-table filter lives inside ON
    correct_row = db_conn.execute(
        """
        SELECT
            COUNT(*) AS returned,
            COUNT(*) FILTER (WHERE failed_cnt = 0) AS zeros
        FROM (
            SELECT v.id, COUNT(s.id) AS failed_cnt
            FROM vendors v
            LEFT JOIN screenings s ON s.vendor_id = v.id AND s.status = 'failed'
            GROUP BY v.id
        ) x
        """
    ).fetchone()

    # Broken LEFT JOIN: right-table filter accidentally placed in WHERE
    broken_row = db_conn.execute(
        """
        SELECT COUNT(*) AS returned
        FROM (
            SELECT v.id, COUNT(s.id) AS failed_cnt
            FROM vendors v
            LEFT JOIN screenings s ON s.vendor_id = v.id
            WHERE s.status = 'failed'
            GROUP BY v.id
        ) x
        """
    ).fetchone()

    assert correct_row["returned"] == total_vendors       # Correct LEFT JOIN keeps EVERY single vendor
    assert correct_row["zeros"] > 0                       # Some vendors genuinely have 0 failed screenings
    assert broken_row["returned"] == total_vendors - correct_row["zeros"]  # WHERE dropped every 0-count vendor!


def test_not_in_null_trap_vs_not_exists(db_conn) -> None:
    """Prove `NOT IN` returns 0 rows when subquery has NULLs, while `NOT EXISTS` returns true leaf vendors."""
    # Confirm parent_vendor_id really contains NULLs in our seeded data
    null_parents = db_conn.execute("SELECT COUNT(*) AS c FROM vendors WHERE parent_vendor_id IS NULL").fetchone()["c"]
    assert null_parents > 0

    # Buggy NOT IN query -> SQL 3-valued logic turns every row into UNKNOWN -> 0 rows!
    not_in_count = db_conn.execute(
        "SELECT COUNT(*) AS c FROM vendors WHERE id NOT IN (SELECT parent_vendor_id FROM vendors)"
    ).fetchone()["c"]
    assert not_in_count == 0                              # The classic production NULL trap!

    # Safe NOT EXISTS query -> returns real leaf vendors (vendors that are nobody's parent)
    not_exists_count = db_conn.execute(
        "SELECT COUNT(*) AS c FROM vendors v WHERE NOT EXISTS (SELECT 1 FROM vendors c WHERE c.parent_vendor_id = v.id)"
    ).fetchone()["c"]

    # Cross-check against NOT IN with explicit `WHERE parent_vendor_id IS NOT NULL`
    not_in_filtered = db_conn.execute(
        "SELECT COUNT(*) AS c FROM vendors WHERE id NOT IN (SELECT parent_vendor_id FROM vendors WHERE parent_vendor_id IS NOT NULL)"
    ).fetchone()["c"]

    assert not_exists_count > 0                           # Real leaf vendors exist
    assert not_exists_count == not_in_filtered            # Exact mathematical match once NULLs are handled!


def test_cross_tenant_integrity_zero_mismatches(db_conn) -> None:
    """Verify every screening's tenant_id matches its vendor's tenant_id (multi-tenant isolation)."""
    mismatches = db_conn.execute(
        """
        SELECT COUNT(*) AS c
        FROM screenings s
        INNER JOIN vendors v ON v.id = s.vendor_id
        WHERE s.tenant_id <> v.tenant_id
        """
    ).fetchone()["c"]
    assert mismatches == 0                                # Zero cross-tenant leaks allowed!


def test_lateral_join_matches_max_started_at(db_conn) -> None:
    """Verify `LEFT JOIN LATERAL (... ORDER BY started_at DESC LIMIT 1)` returns each vendor's true newest screening."""
    mismatches = db_conn.execute(
        """
        WITH lateral_res AS (
            SELECT v.id AS vendor_id, latest.started_at AS lat_ts
            FROM vendors v
            LEFT JOIN LATERAL (
                SELECT s.started_at
                FROM screenings s
                WHERE s.vendor_id = v.id
                ORDER BY s.started_at DESC, s.id DESC
                LIMIT 1
            ) latest ON TRUE
            WHERE v.tenant_id = 1
        ),
        agg_res AS (
            SELECT v.id AS vendor_id, MAX(s.started_at) AS max_ts
            FROM vendors v
            LEFT JOIN screenings s ON s.vendor_id = v.id
            WHERE v.tenant_id = 1
            GROUP BY v.id
        )
        SELECT COUNT(*) AS c
        FROM lateral_res l
        JOIN agg_res a ON a.vendor_id = l.vendor_id
        WHERE l.lat_ts IS DISTINCT FROM a.max_ts
        """
    ).fetchone()["c"]
    assert mismatches == 0                                # LATERAL result equals MAX(started_at) for 100% of Tenant #1 vendors


def test_full_outer_join_q1_vs_q2_conservation(db_conn) -> None:
    """Verify Q1 vs Q2 FULL OUTER JOIN buckets partition the exact union of both quarters with zero double-counting."""
    row = db_conn.execute(
        """
        WITH q1 AS (
            SELECT DISTINCT vendor_id FROM screenings
            WHERE started_at >= TIMESTAMPTZ '2026-01-01 00:00:00+00'
              AND started_at <  TIMESTAMPTZ '2026-04-01 00:00:00+00'
        ),
        q2 AS (
            SELECT DISTINCT vendor_id FROM screenings
            WHERE started_at >= TIMESTAMPTZ '2026-04-01 00:00:00+00'
              AND started_at <  TIMESTAMPTZ '2026-07-01 00:00:00+00'
        )
        SELECT
            COUNT(*) FILTER (WHERE q1.vendor_id IS NOT NULL AND q2.vendor_id IS NOT NULL) AS both_q,
            COUNT(*) FILTER (WHERE q1.vendor_id IS NOT NULL AND q2.vendor_id IS NULL)     AS dropped,
            COUNT(*) FILTER (WHERE q1.vendor_id IS NULL     AND q2.vendor_id IS NOT NULL) AS added,
            COUNT(*)                                                                      AS total_union
        FROM q1
        FULL OUTER JOIN q2 ON q1.vendor_id = q2.vendor_id
        """
    ).fetchone()
    assert row["both_q"] > 0                              # Overlapping active suppliers exist
    assert row["dropped"] > 0 and row["added"] > 0        # Both churn & additions present in synthetic data
    assert row["both_q"] + row["dropped"] + row["added"] == row["total_union"]  # Exact Venn conservation!
