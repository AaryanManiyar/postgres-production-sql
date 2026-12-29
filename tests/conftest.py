"""Shared pytest fixtures for `SQL Project/tests/` (Line-by-Line Commented).

A `conftest.py` file is automatically discovered by pytest — any fixture defined
here can be injected by name into ANY test file in this folder without importing it.
"""

from __future__ import annotations

import sys                                         # Lets us add `SQL Project/scripts` to Python's import path
from pathlib import Path                           # Clean cross-platform path handling

import pytest                                      # Python's standard testing framework

# Add `SQL Project/scripts` to sys.path so we can reuse our existing `db_connection.py`
SCRIPTS_DIR = Path(__file__).resolve().parent.parent / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from db_connection import get_connection           # noqa: E402 — Reuse our local Postgres 18 helper


@pytest.fixture(scope="session")
def db_conn():
    """Open ONE PostgreSQL connection for the entire test session and close it when done.

    Because each test wraps its writes in `with db_conn.transaction(force_rollback=True):`,
    reusing one session connection makes the entire suite run in milliseconds!
    """
    with get_connection("sql_project") as conn:    # Uses `SQL Project/.env` automatically
        yield conn                                 # Hand connection to tests; closes cleanly on exit


@pytest.fixture(scope="session")
def sample_ids(db_conn):
    """Fetch 1 valid tenant, vendor & screening ID so constraint tests have real parent rows."""
    vendor = db_conn.execute(
        "SELECT id, tenant_id, legal_name FROM vendors LIMIT 1"
    ).fetchone()                                   # Grab any valid vendor + its tenant
    screening = db_conn.execute(
        "SELECT id, tenant_id FROM screenings LIMIT 1"
    ).fetchone()                                   # Grab any valid screening + its tenant
    assert vendor is not None and screening is not None, (
        "Run `python scripts/day1_setup_and_seed.py` first so `sql_project` has seeded rows!"
    )
    return {
        "tenant_id": vendor["tenant_id"],          # Real tenant PK
        "vendor_id": vendor["id"],                 # Real vendor PK
        "vendor_name": vendor["legal_name"],       # Existing name inside that tenant (for UNIQUE test)
        "screening_id": screening["id"],           # Real screening PK
        "screening_tenant_id": screening["tenant_id"],
    }
