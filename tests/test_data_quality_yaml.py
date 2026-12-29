r"""Pattern #4 Runner: Turns dbt-style `data_quality.yml` rules into live pytest tests!

Every rule in `data_quality.yml` becomes its own named test case in `pytest -v`.
This is the exact mental model behind `dbt test` (which you'll use in Phase 5!).

Run from `e:\VisionBoard\SQL Project`:
    pytest -v
"""

from __future__ import annotations

from pathlib import Path                           # Locate data_quality.yml reliably

import pytest                                      # Parameterized test generation
import yaml                                        # Parses our declarative YAML rules file
from psycopg import sql                            # Safe SQL identifier quoting (prevents SQL injection!)

YAML_PATH = Path(__file__).resolve().parent / "data_quality.yml"


def _load_yaml_cases() -> list[tuple[str, str, str, str, object]]:
    """Expand `data_quality.yml` into a flat list of (test_id, table, column, rule_name, rule_val)."""
    spec = yaml.safe_load(YAML_PATH.read_text(encoding="utf-8")) or {}
    cases: list[tuple[str, str, str, str, object]] = []

    for table_name, t_cfg in (spec.get("tables") or {}).items():
        if "min_rows" in t_cfg:                    # Table-level row-count freshness check
            cases.append((f"{table_name}::min_rows>={t_cfg['min_rows']}", table_name, "", "min_rows", t_cfg["min_rows"]))
        for col_name, rules in (t_cfg.get("columns") or {}).items():
            for rule_name, rule_val in (rules or {}).items():
                cases.append((f"{table_name}.{col_name}::{rule_name}", table_name, col_name, rule_name, rule_val))
    return cases


ALL_CASES = _load_yaml_cases()                     # Collected once at pytest discovery time


@pytest.mark.parametrize(
    "table_name, col_name, rule_name, rule_val",
    [(t, c, r, v) for _, t, c, r, v in ALL_CASES],
    ids=[cid for cid, *_ in ALL_CASES],            # Gives every rule a clean readable name in pytest -v!
)
def test_yaml_data_quality(db_conn, table_name, col_name, rule_name, rule_val):
    """Execute one declarative YAML data-quality assertion against live `sql_project` data."""
    tbl = sql.Identifier(table_name)               # Safely quote table identifier
    col = sql.Identifier(col_name) if col_name else None

    if rule_name == "min_rows":
        cnt = db_conn.execute(sql.SQL("SELECT COUNT(*) AS c FROM {}").format(tbl)).fetchone()["c"]
        assert cnt >= int(rule_val), f"{table_name} has {cnt} rows, expected >= {rule_val}"

    elif rule_name == "not_null" and rule_val:
        bad = db_conn.execute(
            sql.SQL("SELECT COUNT(*) AS c FROM {} WHERE {} IS NULL").format(tbl, col)
        ).fetchone()["c"]
        assert bad == 0, f"{table_name}.{col_name} has {bad} unexpected NULL rows"

    elif rule_name == "unique" and rule_val:
        dups = db_conn.execute(
            sql.SQL(
                "SELECT COUNT(*) AS c FROM ("
                "  SELECT {col} FROM {tbl} WHERE {col} IS NOT NULL GROUP BY {col} HAVING COUNT(*) > 1"
                ") d"
            ).format(tbl=tbl, col=col)
        ).fetchone()["c"]
        assert dups == 0, f"{table_name}.{col_name} has {dups} duplicate value group(s)"

    elif rule_name == "accepted_values":
        allowed = list(rule_val)
        bad = db_conn.execute(
            sql.SQL("SELECT COUNT(*) AS c FROM {} WHERE {} IS NOT NULL AND NOT ({} = ANY(%s))").format(tbl, col, col),
            (allowed,),
        ).fetchone()["c"]
        assert bad == 0, f"{table_name}.{col_name} has {bad} rows outside {allowed}"

    elif rule_name == "range":
        lo, hi = rule_val["min"], rule_val["max"]
        bad = db_conn.execute(
            sql.SQL("SELECT COUNT(*) AS c FROM {} WHERE {} IS NOT NULL AND ({} < %s OR {} > %s)").format(tbl, col, col, col),
            (lo, hi),
        ).fetchone()["c"]
        assert bad == 0, f"{table_name}.{col_name} has {bad} rows outside [{lo}, {hi}]"

    elif rule_name == "relationships":
        parent_tbl = sql.Identifier(rule_val["to"])
        parent_col = sql.Identifier(rule_val["field"])
        orphans = db_conn.execute(
            sql.SQL(
                "SELECT COUNT(*) AS c FROM {t} child "
                "WHERE child.{c} IS NOT NULL "
                "AND NOT EXISTS (SELECT 1 FROM {pt} p WHERE p.{pc} = child.{c})"
            ).format(t=tbl, c=col, pt=parent_tbl, pc=parent_col)
        ).fetchone()["c"]
        assert orphans == 0, f"{table_name}.{col_name} has {orphans} orphan rows missing in {rule_val['to']}.{rule_val['field']}"

    else:
        pytest.fail(f"Unknown YAML rule '{rule_name}' in data_quality.yml")
