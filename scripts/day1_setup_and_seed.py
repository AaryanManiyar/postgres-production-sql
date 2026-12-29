"""Day 1 Complete Setup & 1,000-Row Realistic Dummy Data Seeder (Line-by-Line Commented).

What this script does when you run `python scripts/day1_setup_and_seed.py`:
  1. Ensures the `sql_project` database exists on your local PostgreSQL 18 server.
  2. Executes `sql/01_schema.sql` to create all 5 tables with PKs, FKs, UNIQUE & CHECKs.
  3. Seeds EXACTLY 1,000 realistic SaaS Vendor & Compliance rows across the 5 tables:
       - 10  tenants            (Enterprise SaaS clients across EU/IN/US/UK)
       - 100 vendors            (Includes parent -> subsidiary corporate trees for Day 8!)
       - 400 screenings         (Includes nested Dow Jones / D&B JSONB payloads for Day 11!)
       - 240 screening_findings (Sanction/PEP/Adverse Media hits)
       - 250 audit_logs         (API, webhook & analyst event trail)
  4. Runs the 3 negative constraint tests (`sql/01_test_constraints.sql`) to prove integrity.
  5. Prints verified row counts and human-readable table sizes.

WARNING (FULL RESET SCRIPT):
  Running this script executes `DROP TABLE ... CASCADE` inside `sql/01_schema.sql`.
  It will NOT create duplicates, but it WILL wipe any manual rows, custom indexes
  (Days 14–15), Materialized Views (Day 17), partitions (Day 18), or Alembic
  migrations (Day 19). Only run this when you want a clean reset back to Day 1!
"""

from __future__ import annotations

import json                                      # Serializes Python dicts into JSON strings for PostgreSQL JSONB columns
import random                                    # Generates deterministic synthetic values (using a fixed seed)
from datetime import datetime, timedelta, timezone  # Creates realistic UTC-aware TIMESTAMPTZ timestamps
from pathlib import Path                         # Clean filesystem path handling

from db_connection import PROJECT_ROOT, ensure_database_exists, get_connection  # Our local Postgres connection helper

# Fix the random seed so every re-run creates the exact same reproducible 1,000 rows
random.seed(20270101)

# Reference pools used to generate realistic B2B compliance & TPRM data
TENANT_SEEDS = [
    ("FinShield Europe GmbH", "enterprise", "EU"),
    ("NordicPay AB", "enterprise", "EU"),
    ("RheinBank AG", "enterprise", "EU"),
    ("IndusCloud Technologies Pvt Ltd", "enterprise", "IN"),
    ("BazaarFin Payments", "growth", "IN"),
    ("Deccan Logistics AI", "starter", "IN"),
    ("Meridian Global Supply Inc", "enterprise", "US"),
    ("ClearLedger Corp", "growth", "US"),
    ("Thames Risk Partners Ltd", "enterprise", "UK"),
    ("Alpine MedTech AG", "growth", "EU"),
]

VENDOR_PREFIXES = [
    "Apex", "Nova", "Vertex", "Helios", "Orion", "Vanguard", "Stratos", "Quantum",
    "Meridian", "Cobalt", "Aegis", "Solstice", "Pinnacle", "Zenith", "Atlas", "Veloce",
    "Nord", "Rhein", "Bavaria", "Indus", "Kestrel", "Boreal", "Crest", "Summit", "Titan",
]
VENDOR_INDUSTRIES = [
    "Logistics", "Cloud Systems", "Data Services", "Semiconductors", "Pharma",
    "Freight", "Cybersecurity", "Payments", "Manufacturing", "Analytics",
]
VENDOR_SUFFIXES = ["GmbH", "AG", "Pvt Ltd", "Inc", "Ltd", "BV", "SAS", "Corp"]
COUNTRIES = ["DE", "IN", "US", "GB", "NL", "FR", "CH", "SG", "AE", "CY"]
RISK_TIERS = ["low", "medium", "high", "critical"]
VENDOR_STATUSES = ["pending", "active", "active", "active", "suspended", "offboarded"]  # Weighted toward 'active'
PROVIDERS = ["dow_jones", "dnb", "sayari", "clearbit"]
FINDING_CATEGORIES = ["sanctions", "pep", "adverse_media", "financial_distress", "cyber_risk"]
SANCTION_LISTS = ["EU_FSF", "OFAC_SDN", "UN_SC", "UK_HMT", "PEP_GLOBAL"]
AUDIT_ACTIONS = [
    ("vendor", "vendor.created"),
    ("vendor", "vendor.risk_updated"),
    ("screening", "screening.started"),
    ("screening", "screening.completed"),
    ("finding", "finding.resolved"),
    ("webhook", "webhook.received"),
]


def random_utc_dt(days_back_max: int = 365) -> datetime:
    """Return a random UTC-aware datetime within the past `days_back_max` days."""
    now = datetime.now(timezone.utc)                           # Always anchor in UTC for TIMESTAMPTZ
    delta_secs = random.randint(60, days_back_max * 86400)     # Random offset between 1 minute and N days ago
    return now - timedelta(seconds=delta_secs)                 # Subtract offset to produce a realistic past timestamp


def run_sql_file(conn, sql_path: Path) -> None:
    """Read a .sql file from disk and execute it on the given PostgreSQL connection."""
    sql_text = sql_path.read_text(encoding="utf-8")            # Load full SQL script text using UTF-8
    conn.execute(sql_text)                                     # Execute the multi-statement script on Postgres


def seed_1000_rows(conn) -> None:
    """Insert exactly 1,000 realistic rows across our 5 compliance tables (10+100+400+240+250)."""

    # ── 1. Insert 10 Tenants ──────────────────────────────────────────────────
    tenant_ids: list[int] = []                                 # Store generated tenant IDs for child FKs
    for name, tier, region in TENANT_SEEDS:                    # Loop over our 10 enterprise customers
        row = conn.execute(
            """
            INSERT INTO tenants (name, plan_tier, region, created_at)
            VALUES (%s, %s, %s, %s)
            RETURNING id
            """,                                               # RETURNING id fetches the auto-generated BIGINT PK
            (name, tier, region, random_utc_dt(500)),          # Parameterized tuple prevents SQL injection
        ).fetchone()
        tenant_ids.append(row["id"])                           # Keep the new tenant's ID in memory

    # ── 2. Insert 100 Vendors (with 3–4 level parent -> subsidiary trees!) ────
    vendor_records: list[tuple[int, int]] = []                 # Stores (vendor_id, tenant_id) pairs for screenings
    vendors_by_tenant: dict[int, list[int]] = {tid: [] for tid in tenant_ids}  # Track vendors per tenant for valid parent links

    for idx in range(100):                                     # Create exactly 100 vendors (10 per tenant)
        tid = tenant_ids[idx % len(tenant_ids)]                # Distribute evenly across all 10 tenants
        prefix = VENDOR_PREFIXES[idx % len(VENDOR_PREFIXES)]   # Pick a realistic company prefix
        ind = VENDOR_INDUSTRIES[(idx // 4) % len(VENDOR_INDUSTRIES)]  # Pick an industry keyword
        suf = VENDOR_SUFFIXES[idx % len(VENDOR_SUFFIXES)]      # Pick a corporate suffix (GmbH, Pvt Ltd, etc.)
        legal_name = f"{prefix} {ind} #{idx + 1} {suf}"        # Guaranteed unique per tenant (matches UNIQUE constraint)
        country = random.choice(COUNTRIES)                     # Random ISO-2 country code
        risk_tier = random.choices(RISK_TIERS, weights=[40, 35, 18, 7], k=1)[0]  # Realistic risk distribution
        status = random.choice(VENDOR_STATUSES)                # Lifecycle status

        # Give ~35% of later vendors a parent_vendor_id inside the SAME tenant (creates 3–4 level UBO trees!)
        existing_in_tenant = vendors_by_tenant[tid]
        parent_id = random.choice(existing_in_tenant) if (existing_in_tenant and random.random() < 0.35) else None

        row = conn.execute(
            """
            INSERT INTO vendors (tenant_id, parent_vendor_id, legal_name, country_code, risk_tier, status, created_at)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            RETURNING id
            """,
            (tid, parent_id, legal_name, country, risk_tier, status, random_utc_dt(360)),
        ).fetchone()
        vid = row["id"]                                        # Capture newly generated vendor PK
        vendor_records.append((vid, tid))                      # Save for screening generation
        vendors_by_tenant[tid].append(vid)                     # Allow future vendors in this tenant to reference this parent

    # ── 3. Insert 400 Screenings (with nested Dow Jones / D&B JSONB payloads) ─
    screening_records: list[tuple[int, int]] = []              # Stores (screening_id, tenant_id) for findings

    for idx in range(400):                                     # Create exactly 400 compliance screenings
        vid, tid = random.choice(vendor_records)               # Pick a valid (vendor, tenant) pair
        provider = random.choice(PROVIDERS)                    # Pick third-party screening API provider
        status = random.choices(["completed", "failed", "running", "queued"], weights=[80, 12, 4, 4], k=1)[0]
        started = random_utc_dt(180)                           # Random start time within last 6 months

        # Only completed/failed jobs have a completed_at timestamp (always >= started_at to satisfy CHECK!)
        if status in ("completed", "failed"):
            duration_mins = random.randint(2, 2400)            # Turnaround between 2 min and 40 hours (creates SLA breaches!)
            completed = started + timedelta(minutes=duration_mins)
        else:
            completed = None                                   # Still in progress

        # Completed screenings receive a numeric 0.00–100.00 risk score
        risk_score = round(random.uniform(5.0, 98.5), 2) if status == "completed" else None

        # Build a realistic nested JSONB payload like Dow Jones / D&B webhooks return
        is_pep = random.random() < 0.18                        # 18% PEP (Politically Exposed Person) match rate
        sanction_hits = [
            {"list": random.choice(SANCTION_LISTS), "score": round(random.uniform(0.65, 0.99), 2)}
            for _ in range(random.randint(0, 3) if (risk_score or 0) > 65 else 0)
        ]
        payload = {
            "provider_ref": f"{provider.upper()[:3]}-{10000 + idx}",  # External provider reference ID
            "pep_match": is_pep,                                      # Boolean flag queryable via @> '{"pep_match": true}'
            "sanctions": sanction_hits,                               # Nested array for jsonb_array_elements() lab
            "jurisdictions": random.sample(COUNTRIES, k=random.randint(1, 3)),  # Array of linked jurisdictions
            "http_status": 503 if status == "failed" else 200,        # Simulated upstream API HTTP code
        }

        row = conn.execute(
            """
            INSERT INTO screenings
                (tenant_id, vendor_id, provider, status, risk_score, started_at, completed_at, raw_payload)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s::jsonb)
            RETURNING id
            """,                                               # ::jsonb casts our JSON string cleanly to binary JSONB
            (tid, vid, provider, status, risk_score, started, completed, json.dumps(payload)),
        ).fetchone()
        screening_records.append((row["id"], tid))             # Save screening PK + tenant_id for findings

    # ── 4. Insert 240 Screening Findings ──────────────────────────────────────
    for _ in range(240):                                       # Create exactly 240 compliance findings
        sid, tid = random.choice(screening_records)            # Attach to a real screening & matching tenant
        category = random.choice(FINDING_CATEGORIES)           # Risk finding type
        severity = random.choices([1, 2, 3, 4, 5], weights=[15, 25, 30, 20, 10], k=1)[0]  # 1..5 severity
        confidence = round(random.uniform(0.550, 0.995), 3)    # Exact 3-decimal NUMERIC confidence
        resolved = random.random() < 0.45                      # 45% already reviewed by an analyst

        conn.execute(
            """
            INSERT INTO screening_findings (screening_id, tenant_id, category, severity, confidence, resolved, created_at)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            """,
            (sid, tid, category, severity, confidence, resolved, random_utc_dt(180)),
        )

    # ── 5. Insert 250 Audit Logs ──────────────────────────────────────────────
    actors = [
        "analyst.de@finshield.eu",
        "ops@induscloud.in",
        "system:dow_jones_worker",
        "system:dnb_webhook",
        "admin@nordicpay.se",
    ]
    for idx in range(250):                                     # Create exactly 250 audit trail events
        vid, tid = random.choice(vendor_records)               # Use valid tenant & entity ID
        entity_type, action = random.choice(AUDIT_ACTIONS)     # Pick matching entity_type & action verb
        actor = random.choice(actors)                          # Human analyst or automated worker
        meta = {
            "request_id": f"req_{idx + 1000}",                 # Correlation ID for log tracing
            "latency_ms": random.randint(12, 1850),            # Simulated API latency in milliseconds
            "source": "webhook" if entity_type == "webhook" else "api",
        }
        conn.execute(
            """
            INSERT INTO audit_logs (tenant_id, entity_type, entity_id, action, actor, metadata, created_at)
            VALUES (%s, %s, %s, %s, %s, %s::jsonb, %s)
            """,
            (tid, entity_type, vid, action, actor, json.dumps(meta), random_utc_dt(180)),
        )


def verify_and_print_summary(conn) -> None:
    """Print row counts, total rows, and human-readable disk sizes for all 5 tables."""
    tables = ["tenants", "vendors", "screenings", "screening_findings", "audit_logs"]
    total_rows = 0
    print("\n=== Day 1 Verification Summary (sql_project) ===")
    for tbl in tables:
        # Query exact row count + total disk size (table heap + indexes) via Postgres system functions
        row = conn.execute(
            f"""
            SELECT
                COUNT(*) AS cnt,
                pg_size_pretty(pg_total_relation_size('{tbl}')) AS total_size
            FROM {tbl}
            """
        ).fetchone()
        total_rows += row["cnt"]
        print(f"  - {tbl:20s}: {row['cnt']:5d} rows | size: {row['total_size']}")
    print(f"  -----------------------------------------------")
    print(f"  TOTAL DUMMY ROWS     : {total_rows:5d} rows\n")


def main() -> None:
    """Orchestrate Day 1 end-to-end: create DB -> run schema -> seed 1,000 rows -> run negative tests."""
    # Step 1: Ensure `sql_project` database exists on local PostgreSQL 18
    ensure_database_exists("sql_project")

    # Step 2 & 3: Connect to `sql_project`, apply schema, and seed 1,000 dummy rows inside a transaction
    with get_connection("sql_project") as conn:
        print("[1/3] Applying schema from sql/01_schema.sql...")
        run_sql_file(conn, PROJECT_ROOT / "sql" / "01_schema.sql")

        print("[2/3] Seeding 1,000 realistic dummy rows...")
        seed_1000_rows(conn)

        conn.commit()                                          # Persist schema + all 1,000 rows atomically!

        # Step 4: Run our 3 negative constraint tests and print PostgreSQL's NOTICE messages
        print("[3/3] Running negative constraint tests from sql/01_test_constraints.sql...")
        conn.add_notice_handler(lambda diag: print(f"  [PG NOTICE] {diag.message_primary}"))
        run_sql_file(conn, PROJECT_ROOT / "sql" / "01_test_constraints.sql")
        conn.commit()

        # Step 5: Print row count & size summary
        verify_and_print_summary(conn)


if __name__ == "__main__":
    main()                                                     # Entry point when run directly from terminal
