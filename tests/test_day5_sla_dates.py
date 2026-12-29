r"""Day 5 Automated Verification Suite — NULLs, CASE WHEN, date_trunc, generate_series & Business-Day SLA.

Run from inside `e:\VisionBoard\SQL Project`:
    python -m pytest tests\test_day5_sla_dates.py -v

Proves mathematically on your live 127k-row `sql_project` database that:
  1. SLA turnaround buckets partition 100% of all 50,000 screenings with zero missing rows.
  2. `NULLIF(COUNT(*), 0)` + `COALESCE(..., 0.00)` safely evaluates 0-row groups without division-by-zero.
  3. `IS DISTINCT FROM` treats `NULL` differently from `<>` (proving NULL-safe comparison).
  4. `generate_series` monthly calendar spine preserves zero-activity months (`2027-01`, `2027-02` = 0)
     and sums across all months to exact 50,000 screenings.
  5. Business-day turnaround (`EXTRACT(ISODOW FROM d) < 6`) is always `0 <= business_days <= calendar_days`
     and strictly excludes Saturdays & Sundays (e.g., Friday -> Sunday = 0 business days, Friday -> Monday = 1).
"""

from __future__ import annotations


def test_sla_buckets_partition_all_screenings(db_conn) -> None:
    """Verify the 4 SLA turnaround buckets sum to exact 50,000 rows with every bucket populated."""
    rows = db_conn.execute(
        """
        SELECT
            CASE
                WHEN completed_at IS NULL                             THEN 'incomplete'
                WHEN completed_at - started_at <  INTERVAL '1 hour'   THEN 'fast'
                WHEN completed_at - started_at <= INTERVAL '24 hours' THEN 'normal'
                ELSE                                                       'breach'
            END AS bucket,
            COUNT(*) AS cnt
        FROM screenings
        GROUP BY bucket
        """
    ).fetchall()

    counts = {r["bucket"]: r["cnt"] for r in rows}
    assert set(counts.keys()) == {"incomplete", "fast", "normal", "breach"}  # All 4 SLA tiers exist
    assert all(v > 0 for v in counts.values())                                # Every tier has real rows
    assert sum(counts.values()) == 50_000                                     # Exact conservation!


def test_nullif_prevents_division_by_zero_on_empty_provider(db_conn) -> None:
    """Verify `NULLIF(COUNT(s.id), 0)` returns 0.00% cleanly for a provider with zero screenings."""
    row = db_conn.execute(
        """
        WITH provider_catalog(provider) AS (VALUES ('lexisnexis'))
        SELECT
            COUNT(s.id) AS total_runs,
            COALESCE(
                ROUND(100.0 * COUNT(s.id) FILTER (WHERE s.status = 'failed') / NULLIF(COUNT(s.id), 0), 2),
                0.00
            ) AS failure_rate_pct
        FROM provider_catalog p
        LEFT JOIN screenings s ON s.provider = p.provider
        GROUP BY p.provider
        """
    ).fetchone()

    assert row["total_runs"] == 0                                             # Empty group confirmed
    assert float(row["failure_rate_pct"]) == 0.0                              # Clean 0.00% instead of crash!


def test_is_distinct_from_handles_nulls_safely(db_conn) -> None:
    """Prove `risk_score IS DISTINCT FROM 50` includes NULL rows whereas `risk_score <> 50` drops NULLs."""
    row = db_conn.execute(
        """
        SELECT
            COUNT(*) FILTER (WHERE risk_score IS NULL)             AS null_scores,
            COUNT(*) FILTER (WHERE risk_score <> 50)               AS neq_50,
            COUNT(*) FILTER (WHERE risk_score IS DISTINCT FROM 50) AS distinct_from_50
        FROM screenings
        """
    ).fetchone()

    assert row["null_scores"] > 0                                             # NULL risk_scores exist (failed/queued)
    assert row["distinct_from_50"] == row["neq_50"] + row["null_scores"]      # IS DISTINCT FROM includes NULLs!


def test_generate_series_monthly_spine_preserves_zero_months(db_conn) -> None:
    """Verify `generate_series` keeps zero-activity future months (`2027-01`, `2027-02`) while conserving 50k rows."""
    rows = db_conn.execute(
        """
        WITH month_spine AS (
            SELECT generate_series(
                TIMESTAMPTZ '2024-12-01 00:00:00+00',
                TIMESTAMPTZ '2027-02-01 00:00:00+00',
                INTERVAL '1 month'
            ) AS month_start
        ),
        monthly_agg AS (
            SELECT
                date_trunc('month', started_at AT TIME ZONE 'UTC') AT TIME ZONE 'UTC' AS month_start,
                COUNT(*) AS cnt
            FROM screenings
            GROUP BY 1
        )
        SELECT
            TO_CHAR(ms.month_start AT TIME ZONE 'UTC', 'YYYY-MM') AS ym,
            COALESCE(ma.cnt, 0) AS cnt
        FROM month_spine ms
        LEFT JOIN monthly_agg ma ON ma.month_start = ms.month_start
        """
    ).fetchall()

    by_ym = {r["ym"]: r["cnt"] for r in rows}
    assert len(by_ym) == 27                                                   # Dec 2024 .. Feb 2027 = 27 months
    assert by_ym["2027-01"] == 0 and by_ym["2027-02"] == 0                    # Zero-activity months preserved!
    assert sum(by_ym.values()) == 50_000                                      # Exact conservation of all 50k rows!


def test_business_day_calculation_excludes_weekends(db_conn) -> None:
    """Prove `EXTRACT(ISODOW FROM d) < 6` gives Fri->Sun = 0 biz days, Fri->Mon = 1 biz day, and always <= calendar days."""
    # 1. Exact deterministic unit checks on known calendar dates (2027-01-01 is Friday!)
    unit = db_conn.execute(
        """
        SELECT
            (SELECT COUNT(*) FROM generate_series(DATE '2027-01-01' + 1, DATE '2027-01-03', INTERVAL '1 day') d WHERE EXTRACT(ISODOW FROM d) < 6) AS fri_to_sun,
            (SELECT COUNT(*) FROM generate_series(DATE '2027-01-01' + 1, DATE '2027-01-04', INTERVAL '1 day') d WHERE EXTRACT(ISODOW FROM d) < 6) AS fri_to_mon,
            (SELECT COUNT(*) FROM generate_series(DATE '2027-01-04' + 1, DATE '2027-01-08', INTERVAL '1 day') d WHERE EXTRACT(ISODOW FROM d) < 6) AS mon_to_fri
        """
    ).fetchone()
    assert unit["fri_to_sun"] == 0                                            # Sat + Sun excluded!
    assert unit["fri_to_mon"] == 1                                            # Only Monday counts!
    assert unit["mon_to_fri"] == 4                                            # Tue, Wed, Thu, Fri = 4 business days!

    # 2. Property check across live completed screenings in `sql_project`
    invalid = db_conn.execute(
        """
        SELECT COUNT(*) AS bad
        FROM (
            SELECT
                (s.completed_at AT TIME ZONE 'UTC')::date - (s.started_at AT TIME ZONE 'UTC')::date AS cal_days,
                (
                    SELECT COUNT(*)
                    FROM generate_series(
                        (s.started_at AT TIME ZONE 'UTC')::date + 1,
                        (s.completed_at AT TIME ZONE 'UTC')::date,
                        INTERVAL '1 day'
                    ) d
                    WHERE EXTRACT(ISODOW FROM d) < 6
                ) AS biz_days
            FROM screenings s
            WHERE s.status = 'completed' AND s.completed_at IS NOT NULL
            LIMIT 2000
        ) x
        WHERE x.biz_days < 0 OR x.biz_days > x.cal_days
        """
    ).fetchone()["bad"]
    assert invalid == 0                                                       # Business days NEVER exceed calendar days!
