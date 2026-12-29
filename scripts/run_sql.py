r"""Reusable SQL Runner — Execute any `.sql` file on your local `sql_project` DB.

Usage (from inside `e:\VisionBoard\SQL Project`):
    python scripts\run_sql.py sql\01_test_constraints.sql

Prints all PostgreSQL RAISE NOTICE messages (great for DO $$ tests!) and any
SELECT result rows cleanly without asking for your password (uses `.env`).
"""

from __future__ import annotations

import sys                                         # Reads the .sql filename passed on the command line
from pathlib import Path                           # Resolves file paths safely across OSes

from db_connection import PROJECT_ROOT, get_connection  # Our local PostgreSQL 18 connection helper


def main() -> None:
    """Load the requested .sql file, run it against `sql_project`, and print notices/results."""
    if len(sys.argv) < 2:                          # Make sure the user passed a .sql file path
        print("Usage: python scripts\\run_sql.py <path_to_sql_file>")
        sys.exit(1)

    sql_path = Path(sys.argv[1])                   # Turn CLI argument into a Path object
    if not sql_path.is_absolute():                 # Allow relative paths like `sql\01_test_constraints.sql`
        sql_path = (PROJECT_ROOT / sql_path).resolve()

    if not sql_path.exists():                      # Friendly error if file path is mistyped
        print(f"[ERROR] SQL file not found: {sql_path}")
        sys.exit(1)

    sql_text = sql_path.read_text(encoding="utf-8")  # Read full SQL / PL/pgSQL script text

    with get_connection("sql_project") as conn:    # Open a transaction on local `sql_project`
        # Attach a notice handler so PostgreSQL `RAISE NOTICE` lines print immediately in our terminal
        conn.add_notice_handler(lambda diag: print(f"  [NOTICE] {diag.message_primary}"))

        print(f"Running {sql_path.name} on 'sql_project'...\n")
        cur = conn.execute(sql_text)               # Execute the SQL file

        # If the final statement was a SELECT (returns rows), print up to 25 rows cleanly
        if cur.description is not None:
            rows = cur.fetchmany(25)               # Fetch first 25 rows as dicts
            for r in rows:
                print(" ", dict(r))

        conn.commit()                              # Commit transaction cleanly on success
        print("\n[OK] Done!")


if __name__ == "__main__":
    main()                                         # Entry point when run from terminal
