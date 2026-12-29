"""Reusable, line-by-line commented PostgreSQL 18 connection helper for SQL Project.

Reads connection settings from `SQL Project/.env` (or environment variables).
If PGPASSWORD is not set, it safely prompts you in the terminal without echoing.
"""

from __future__ import annotations

import getpass                      # Built-in Python module to prompt for passwords without showing keystrokes
import os                           # Built-in module to read environment variables
from contextlib import contextmanager  # Lets us build a `with get_connection() as conn:` resource manager
from pathlib import Path            # Cross-platform object-oriented filesystem paths
from typing import Iterator         # Type hint for generator functions

import psycopg                      # Modern PostgreSQL driver for Python (psycopg v3)
from dotenv import load_dotenv      # Loads KEY=VALUE pairs from a local .env file into os.environ
from psycopg.rows import dict_row   # Makes every fetched SQL row behave like a Python dict (row["name"])

# Locate the `SQL Project` root folder (parent of `scripts/`)
PROJECT_ROOT = Path(__file__).resolve().parent.parent

# Load `SQL Project/.env` if it exists; override=False keeps already-set terminal env vars intact
load_dotenv(PROJECT_ROOT / ".env", override=False)

# Cache the prompted password in memory during a single script run so we only ask once
_CACHED_PASSWORD: str | None = None


def get_connection_params(database: str | None = None) -> dict[str, str | int]:
    """Assemble PostgreSQL connection parameters with sensible local defaults."""
    global _CACHED_PASSWORD  # Access our module-level cached password

    # Read each connection setting from environment (loaded from .env), falling back to local PG 18 defaults
    host = os.environ.get("PGHOST", "localhost")            # Local machine hostname
    port = int(os.environ.get("PGPORT", "5432"))            # Standard PostgreSQL TCP port
    dbname = database or os.environ.get("PGDATABASE", "sql_project")  # Target database name
    user = os.environ.get("PGUSER", "postgres")             # Default PostgreSQL superuser
    password = os.environ.get("PGPASSWORD", "")             # Password from .env or shell

    # If no password was supplied in .env or shell, ask once securely in the terminal
    if not password:
        if _CACHED_PASSWORD is None:
            _CACHED_PASSWORD = getpass.getpass(f"Enter local PostgreSQL password for user '{user}': ")
        password = _CACHED_PASSWORD

    # Return a clean dictionary that psycopg.connect(**params) accepts directly
    return {
        "host": host,
        "port": port,
        "dbname": dbname,
        "user": user,
        "password": password,
        "connect_timeout": 10,  # Fail fast after 10s instead of hanging forever if Postgres is stopped
    }


@contextmanager
def get_connection(database: str | None = None, *, autocommit: bool = False) -> Iterator[psycopg.Connection]:
    """Open a PostgreSQL connection and guarantee it closes cleanly when exiting the `with` block.

    Usage:
        with get_connection() as conn:
            rows = conn.execute("SELECT * FROM tenants").fetchall()
    """
    # Build connection parameters dictionary
    params = get_connection_params(database=database)

    # Open the TCP connection to PostgreSQL using dict_row so columns are accessible by name
    conn = psycopg.connect(**params, row_factory=dict_row, autocommit=autocommit)
    try:
        yield conn          # Hand the live connection to the caller's `with` block
    except Exception:
        if not autocommit:  # Roll back any uncommitted partial writes if an error occurred
            conn.rollback()
        raise               # Re-raise the original exception so the caller sees what failed
    finally:
        conn.close()        # Always close the socket to prevent leaking DB connections


def ensure_database_exists(target_db: str = "sql_project") -> None:
    """Connect to the built-in `postgres` database and create `target_db` if it doesn't exist yet."""
    # CREATE DATABASE cannot run inside a transaction block, so we MUST use autocommit=True
    with get_connection(database="postgres", autocommit=True) as conn:
        # Query PostgreSQL's system catalog `pg_database` to check if `target_db` already exists
        row = conn.execute(
            "SELECT 1 FROM pg_database WHERE datname = %s",  # %s is a safe parameterized placeholder (prevents SQL injection!)
            (target_db,),
        ).fetchone()

        if row is None:
            # Safely quote the identifier to prevent SQL injection even on DDL statements
            safe_name = target_db.replace('"', '""')
            conn.execute(f'CREATE DATABASE "{safe_name}"')
            print(f"[DB] Created new database '{target_db}'.")
        else:
            print(f"[DB] Database '{target_db}' already exists.")


if __name__ == "__main__":
    # Quick connection smoke-test when you run `python scripts/db_connection.py` directly
    ensure_database_exists()
    with get_connection() as conn:
        info = conn.execute("SELECT current_database() AS db, version() AS ver").fetchone()
        print(f"[OK] Connected to '{info['db']}' -> {info['ver']}")
