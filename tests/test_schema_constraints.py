r"""Pattern #1: Production pytest + psycopg Parameterized Constraint Tests.

Every test runs inside `with db_conn.transaction(force_rollback=True):`, which
uses a PostgreSQL SAVEPOINT and rolls back automatically — so tests NEVER leave
dirty rows behind in `sql_project`!

Run from `e:\VisionBoard\SQL Project`:
    pytest -v
"""

from __future__ import annotations

import psycopg.errors as pg_err                    # Typed PostgreSQL exception classes (CheckViolation, UniqueViolation, etc.)
import pytest                                      # Testing framework + @pytest.mark.parametrize


# ── 1. Parameterized `screenings` CHECK & FK Constraint Tests ────────────────
# Notice how 5 separate test cases are written cleanly in ONE function!
@pytest.mark.parametrize(
    "label, provider, status, risk_score, expected_error",
    [
        ("risk_score > 100",       "dow_jones", "completed", 150.00, pg_err.CheckViolation),
        ("risk_score < 0",         "dow_jones", "completed", -1.00,  pg_err.CheckViolation),
        ("invalid provider",       "google",    "completed", 50.00,  pg_err.CheckViolation),
        ("invalid status",         "dnb",       "archived",  50.00,  pg_err.CheckViolation),
        ("risk_score overflow",    "sayari",    "completed", 9999.0, pg_err.NumericValueOutOfRange),
    ],
)
def test_screenings_invalid_values(db_conn, sample_ids, label, provider, status, risk_score, expected_error):
    """Verify PostgreSQL rejects invalid provider, status, and risk_score values on `screenings`."""
    with db_conn.transaction(force_rollback=True):             # Open SAVEPOINT that ALWAYS rolls back
        with pytest.raises(expected_error):                    # Assert Postgres raises this EXACT error class
            db_conn.execute(
                """
                INSERT INTO screenings (tenant_id, vendor_id, provider, status, risk_score)
                VALUES (%s, %s, %s, %s, %s)
                """,
                (sample_ids["tenant_id"], sample_ids["vendor_id"], provider, status, risk_score),
            )


def test_screening_completed_before_started_rejected(db_conn, sample_ids):
    """Verify cross-column CHECK rejects `completed_at < started_at`."""
    with db_conn.transaction(force_rollback=True):
        with pytest.raises(pg_err.CheckViolation):             # chk_screening_time_order
            db_conn.execute(
                """
                INSERT INTO screenings (tenant_id, vendor_id, provider, status, started_at, completed_at)
                VALUES (%s, %s, 'dnb', 'completed', NOW(), NOW() - INTERVAL '2 hours')
                """,
                (sample_ids["tenant_id"], sample_ids["vendor_id"]),
            )


# ── 2. Parameterized `vendors` Constraint Tests ──────────────────────────────
@pytest.mark.parametrize(
    "label, tenant_override, legal_name, country_code, risk_tier, expected_error",
    [
        ("orphan tenant_id",     999999, "Ghost Supplier GmbH", "DE",  "low",      pg_err.ForeignKeyViolation),
        ("lowercase country",    None,   "Bad Country AG",      "de",  "low",      pg_err.CheckViolation),
        ("3-letter country",     None,   "Too Long Country",    "DEU", "low",      pg_err.StringDataRightTruncation),
        ("invalid risk_tier",    None,   "Bad Tier Ltd",        "IN",  "extreme",  pg_err.CheckViolation),
    ],
)
def test_vendors_invalid_values(db_conn, sample_ids, label, tenant_override, legal_name, country_code, risk_tier, expected_error):
    """Verify FK, regex CHECK, CHAR(2) length, and risk_tier CHECK on `vendors`."""
    tid = tenant_override if tenant_override is not None else sample_ids["tenant_id"]
    with db_conn.transaction(force_rollback=True):
        with pytest.raises(expected_error):
            db_conn.execute(
                """
                INSERT INTO vendors (tenant_id, legal_name, country_code, risk_tier)
                VALUES (%s, %s, %s, %s)
                """,
                (tid, legal_name, country_code, risk_tier),
            )


def test_vendors_duplicate_name_same_tenant_rejected(db_conn, sample_ids):
    """Verify UNIQUE (tenant_id, legal_name) blocks duplicate vendor names within one tenant."""
    with db_conn.transaction(force_rollback=True):
        with pytest.raises(pg_err.UniqueViolation):            # uq_vendors_tenant_name
            db_conn.execute(
                "INSERT INTO vendors (tenant_id, legal_name, country_code) VALUES (%s, %s, 'DE')",
                (sample_ids["tenant_id"], sample_ids["vendor_name"]),
            )


def test_vendors_self_parent_loop_rejected(db_conn, sample_ids):
    """Verify chk_vendor_not_own_parent prevents a vendor pointing to itself."""
    with db_conn.transaction(force_rollback=True):
        with pytest.raises(pg_err.CheckViolation):
            db_conn.execute(
                "UPDATE vendors SET parent_vendor_id = id WHERE id = %s",
                (sample_ids["vendor_id"],),
            )


def test_tenants_on_delete_restrict_blocks_deletion(db_conn, sample_ids):
    """Verify ON DELETE RESTRICT raises RestrictViolation when deleting a tenant with vendors."""
    with db_conn.transaction(force_rollback=True):
        with pytest.raises(pg_err.RestrictViolation):          # SQLSTATE 23001
            db_conn.execute("DELETE FROM tenants WHERE id = %s", (sample_ids["tenant_id"],))


# ── 3. Parameterized `screening_findings` Tests (including NUMERIC(4,3)!) ────
@pytest.mark.parametrize(
    "label, category, severity, confidence, expected_error",
    [
        ("severity = 9 (> 5)",          "sanctions", 9, 0.900, pg_err.CheckViolation),
        ("severity = 0 (< 1)",          "sanctions", 0, 0.900, pg_err.CheckViolation),
        ("confidence = 1.5 (> 1)",      "sanctions", 3, 1.500, pg_err.CheckViolation),
        ("confidence = 90 (overflow)",  "sanctions", 3, 90,    pg_err.NumericValueOutOfRange),
        ("invalid category",            "unknown",   3, 0.850, pg_err.CheckViolation),
    ],
)
def test_screening_findings_constraints(db_conn, sample_ids, label, category, severity, confidence, expected_error):
    """Verify severity CHECK, confidence NUMERIC(4,3) overflow, and category CHECK."""
    with db_conn.transaction(force_rollback=True):
        with pytest.raises(expected_error):
            db_conn.execute(
                """
                INSERT INTO screening_findings (screening_id, tenant_id, category, severity, confidence)
                VALUES (%s, %s, %s, %s, %s)
                """,
                (sample_ids["screening_id"], sample_ids["screening_tenant_id"], category, severity, confidence),
            )
