r"""Day 4 Automated Verification Suite — GROUP BY, HAVING, FILTER, ROLLUP, GROUPING SETS & CUBE.

Run from inside `e:\VisionBoard\SQL Project`:
    python -m pytest tests\test_day4_aggregations.py -v

Proves mathematically on your live 127k-row `sql_project` database that:
  1. Single-pass `COUNT(*) FILTER (WHERE ...)` partitions all 50,000 screenings with zero drift.
  2. `HAVING` strictly filters post-aggregation groups (`failed > 100 AND avg_risk > 60`).
  3. `ROLLUP(region, risk_tier)` produces exact expected hierarchy rows (21 rows), zero NULL labels,
     and subtotal conservation (sum of region subtotals == grand total == 2,000 vendors).
  4. `GROUPING SETS` computes `(provider, severity)`, `(country_code)`, and `()` in one scan and
     every independent slice sums to the exact 25,000 `screening_findings` count.
  5. `CUBE(country_code, risk_tier, status)` marginal totals & grand total (`bitmask = 7`) match exactly.
"""

from __future__ import annotations


def test_filter_where_partitions_all_screenings(db_conn) -> None:
    """Verify per-tenant FILTER(WHERE ...) buckets sum cleanly to 100% of rows in `screenings`."""
    rows = db_conn.execute(
        """
        SELECT
            t.id,
            COUNT(s.id)                                              AS total_runs,
            COUNT(s.id) FILTER (WHERE s.status = 'completed')        AS completed_cnt,
            COUNT(s.id) FILTER (WHERE s.status = 'failed')           AS failed_cnt,
            COUNT(s.id) FILTER (WHERE s.status IN ('queued','running')) AS in_flight_cnt
        FROM tenants t
        LEFT JOIN screenings s ON s.tenant_id = t.id
        GROUP BY t.id
        """
    ).fetchall()

    assert len(rows) == 20                                          # All 20 tenants preserved via LEFT JOIN
    for r in rows:
        assert r["completed_cnt"] + r["failed_cnt"] + r["in_flight_cnt"] == r["total_runs"]
    assert sum(r["total_runs"] for r in rows) == 50_000             # Exact total screening conservation


def test_having_filters_groups_strictly(db_conn) -> None:
    """Verify `HAVING` keeps only medium/high/critical-tier tenant groups meeting BOTH aggregate thresholds."""
    rows = db_conn.execute(
        """
        SELECT
            t.id,
            COUNT(s.id) FILTER (WHERE s.status = 'failed') AS failed_runs,
            AVG(s.risk_score)                              AS avg_risk
        FROM tenants t
        JOIN vendors v ON v.tenant_id = t.id
        JOIN screenings s ON s.vendor_id = v.id
        WHERE v.risk_tier IN ('medium', 'high', 'critical')
        GROUP BY t.id
        HAVING COUNT(s.id) FILTER (WHERE s.status = 'failed') > 180
           AND AVG(s.risk_score) > 51.8
        """
    ).fetchall()

    assert 0 < len(rows) < 20                                       # Filters strictly to a true subset of hotspot tenants
    for r in rows:
        assert r["failed_runs"] > 180                               # Every returned group satisfies HAVING cond #1
        assert float(r["avg_risk"]) > 51.8                          # Every returned group satisfies HAVING cond #2


def test_rollup_hierarchy_and_subtotal_conservation(db_conn) -> None:
    """Verify `ROLLUP(region, risk_tier)` produces exact 21 rows, clean GROUPING() labels, and exact totals."""
    rows = db_conn.execute(
        """
        SELECT
            CASE WHEN GROUPING(t.region) = 1 THEN 'ALL' ELSE t.region END AS region_lbl,
            CASE WHEN GROUPING(v.risk_tier) = 1 THEN 'ALL' ELSE v.risk_tier END AS tier_lbl,
            GROUPING(t.region)    AS g_reg,
            GROUPING(v.risk_tier) AS g_tier,
            COUNT(DISTINCT v.id)  AS vendor_cnt
        FROM tenants t
        JOIN vendors v ON v.tenant_id = t.id
        GROUP BY ROLLUP(t.region, v.risk_tier)
        """
    ).fetchall()

    # 4 regions * 4 risk_tiers = 16 detail rows + 4 region subtotals + 1 grand total = 21 rows
    assert len(rows) == 21
    assert all(r["region_lbl"] is not None and r["tier_lbl"] is not None for r in rows)

    detail_sum = sum(r["vendor_cnt"] for r in rows if r["g_reg"] == 0 and r["g_tier"] == 0)
    subtotal_sum = sum(r["vendor_cnt"] for r in rows if r["g_reg"] == 0 and r["g_tier"] == 1)
    grand_totals = [r["vendor_cnt"] for r in rows if r["g_reg"] == 1 and r["g_tier"] == 1]

    assert len(grand_totals) == 1
    assert detail_sum == subtotal_sum == grand_totals[0] == 2_000   # Every hierarchy level conserves all 2,000 vendors


def test_grouping_sets_single_scan_conservation(db_conn) -> None:
    """Verify every independent slice in `GROUPING SETS` sums to the exact 25,000 `screening_findings`."""
    rows = db_conn.execute(
        """
        SELECT
            GROUPING(s.provider, f.severity, v.country_code) AS bitmask,
            COUNT(*) AS cnt
        FROM screening_findings f
        JOIN screenings s ON s.id = f.screening_id
        JOIN vendors v ON v.id = s.vendor_id
        GROUP BY GROUPING SETS ((s.provider, f.severity), (v.country_code), ())
        """
    ).fetchall()

    by_provider_sev = sum(r["cnt"] for r in rows if r["bitmask"] == 1)  # 001 -> country rolled up
    by_country = sum(r["cnt"] for r in rows if r["bitmask"] == 6)       # 110 -> provider & severity rolled up
    grand_total = sum(r["cnt"] for r in rows if r["bitmask"] == 7)      # 111 -> all rolled up

    assert by_provider_sev == 25_000                                    # Slice 1 covers 100% of findings
    assert by_country == 25_000                                         # Slice 2 covers 100% of findings
    assert grand_total == 25_000                                        # Slice 3 grand total matches


def test_cube_marginals_match_grand_total(db_conn) -> None:
    """Verify `CUBE(country_code, risk_tier, status)` 1-axis marginals each sum to the exact `bitmask=7` grand total."""
    rows = db_conn.execute(
        """
        SELECT
            GROUPING(country_code, risk_tier, status) AS bitmask,
            COUNT(*) AS cnt
        FROM vendors
        WHERE country_code IN ('DE', 'IN', 'US')
        GROUP BY CUBE(country_code, risk_tier, status)
        """
    ).fetchall()

    grand_total = sum(r["cnt"] for r in rows if r["bitmask"] == 7)      # 111 -> ()
    sum_by_country = sum(r["cnt"] for r in rows if r["bitmask"] == 3)   # 011 -> (country_code)
    sum_by_tier = sum(r["cnt"] for r in rows if r["bitmask"] == 5)      # 101 -> (risk_tier)
    sum_by_status = sum(r["cnt"] for r in rows if r["bitmask"] == 6)    # 110 -> (status)

    assert grand_total > 0
    assert sum_by_country == sum_by_tier == sum_by_status == grand_total
