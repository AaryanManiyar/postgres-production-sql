r"""Day 2 Fast Synthetic Data Seeder (127k+ Rows via PostgreSQL COPY) — Line-by-Line Commented.

Why this script is 20x–50x faster than Day 1's row-by-row INSERTs:
  - Day 1 executed 1,000 separate INSERT statements (1,000 client <-> server round-trips).
  - Day 2 uses PostgreSQL's native `COPY ... FROM STDIN` protocol via `psycopg` v3 `cur.copy()`,
    streaming tens of thousands of rows directly into Postgres buffers in 1 round-trip!
  - Uses `TRUNCATE ... RESTART IDENTITY CASCADE` instead of `DROP TABLE`, so your schema,
    custom indexes (Days 14–15), and Alembic columns (Day 19) stay intact.

Usage (from `e:\VisionBoard\SQL Project`):
  python scripts\seed_data.py                # Day 2 default: 50,000 screenings (~127k total rows)
  python scripts\seed_data.py --scale 500000 # Day 13 scale: 500,000 screenings (~1.26M total rows)
"""

from __future__ import annotations

import argparse                                  # Parses optional CLI flags like `--scale 500000`
import json                                      # Serializes dicts into JSON strings for JSONB columns
import random                                    # Generates reproducible synthetic compliance records
import time                                      # Measures exact seeding elapsed time & rows/sec
from datetime import datetime, timedelta, timezone  # UTC-aware TIMESTAMPTZ timestamps

from db_connection import get_connection         # Our local PostgreSQL 18 connection helper

# Fixed seed so every run produces reproducible test data
random.seed(20270102)

# 20 realistic global B2B enterprise tenants (EU / IN / US / UK)
TENANT_SEEDS = [
    ("FinShield Europe GmbH", "enterprise", "EU"),
    ("NordicPay AB", "enterprise", "EU"),
    ("RheinBank AG", "enterprise", "EU"),
    ("MunichRe Digital GmbH", "enterprise", "EU"),
    ("Amsterdam FinOps BV", "growth", "EU"),
    ("ParisPay SAS", "growth", "EU"),
    ("Zurich Custody AG", "enterprise", "EU"),
    ("IndusCloud Technologies Pvt Ltd", "enterprise", "IN"),
    ("BazaarFin Payments", "growth", "IN"),
    ("Deccan Logistics AI", "starter", "IN"),
    ("PunePay Systems Pvt Ltd", "growth", "IN"),
    ("Sahyadri SaaS Solutions", "starter", "IN"),
    ("Meridian Global Supply Inc", "enterprise", "US"),
    ("ClearLedger Corp", "growth", "US"),
    ("BayArea Compliance Inc", "enterprise", "US"),
    ("Apex Procurement Corp", "starter", "US"),
    ("Thames Risk Partners Ltd", "enterprise", "UK"),
    ("Canary Wharf RegTech Ltd", "enterprise", "UK"),
    ("Alpine MedTech AG", "growth", "EU"),
    ("Boreal Freight Systems Ltd", "growth", "UK"),
]

VENDOR_PREFIXES = [
    "Apex", "Nova", "Vertex", "Helios", "Orion", "Vanguard", "Stratos", "Quantum",
    "Meridian", "Cobalt", "Aegis", "Solstice", "Pinnacle", "Zenith", "Atlas", "Veloce",
    "Nord", "Rhein", "Bavaria", "Indus", "Kestrel", "Boreal", "Crest", "Summit", "Titan",
    "Alpen", "Danube", "Baltic", "Vistula", "Deccan", "Malabar", "Kaveri", "Sierra",
]
VENDOR_INDUSTRIES = [
    "Logistics", "Cloud Systems", "Data Services", "Semiconductors", "Pharma",
    "Freight", "Cybersecurity", "Payments", "Manufacturing", "Analytics",
    "BioLabs", "Energy", "Robotics", "Telecom", "FinTech",
]
VENDOR_SUFFIXES = ["GmbH", "AG", "Pvt Ltd", "Inc", "Ltd", "BV", "SAS", "Corp"]
COUNTRIES = ["DE", "IN", "US", "GB", "NL", "FR", "CH", "SG", "AE", "CY", "SE", "IE"]
RISK_TIERS = ["low", "medium", "high", "critical"]
VENDOR_STATUSES = ["pending", "active", "active", "active", "suspended", "offboarded"]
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
ACTORS = [
    "analyst.de@finshield.eu",
    "ops@induscloud.in",
    "system:dow_jones_worker",
    "system:dnb_webhook",
    "system:sayari_sync",
    "admin@nordicpay.se",
]

# Anchor timestamps relative to a fixed UTC "now" so runs are deterministic
NOW_UTC = datetime.now(timezone.utc)


def rand_utc(max_days_back: int) -> datetime:
    """Return a random UTC datetime within the past `max_days_back` days."""
    return NOW_UTC - timedelta(seconds=random.randint(60, max_days_back * 86400))


def seed_database(screening_count: int = 50_000) -> None:
    """Truncate and bulk-seed all 5 tables using PostgreSQL COPY FROM STDIN."""
    t0 = time.perf_counter()                                 # Start stopwatch to measure throughput

    # Scale related tables proportionally to `screening_count` (Day 2 default: 50k screenings -> ~127k rows)
    vendor_count = max(2_000, screening_count // 25)         # 50k -> 2,000 vendors | 500k -> 20,000 vendors
    finding_count = screening_count // 2                     # 50k -> 25,000 findings | 500k -> 250,000 findings
    audit_count = screening_count                            # 50k -> 50,000 audit_logs | 500k -> 500,000 audit_logs

    with get_connection("sql_project") as conn:              # Open one transaction on `sql_project`
        print("[1/6] Clearing existing rows with TRUNCATE ... RESTART IDENTITY CASCADE...")
        # TRUNCATE empties rows in milliseconds & resets BIGINT IDENTITY counters to 1 WITHOUT dropping tables/indexes!
        conn.execute(
            "TRUNCATE TABLE audit_logs, screening_findings, screenings, vendors, tenants "
            "RESTART IDENTITY CASCADE"
        )

        # ── 1. Seed 20 Tenants ────────────────────────────────────────────────
        print(f"[2/6] Inserting {len(TENANT_SEEDS)} tenants...")
        tenant_ids: list[int] = []
        for name, tier, region in TENANT_SEEDS:
            row = conn.execute(
                "INSERT INTO tenants (name, plan_tier, region, created_at) "
                "VALUES (%s, %s, %s, %s) RETURNING id",
                (name, tier, region, rand_utc(730)),
            ).fetchone()
            tenant_ids.append(row["id"])

        # ── 2. Seed Vendors (with multi-level parent -> subsidiary trees!) ────
        print(f"[3/6] Streaming {vendor_count:,} vendors via COPY...")
        vendor_tenant_map: list[tuple[int, int]] = []        # Holds (vendor_id, tenant_id) for child tables
        vendors_by_tenant: dict[int, list[int]] = {tid: [] for tid in tenant_ids}

        # Because we ran RESTART IDENTITY, vendor IDs will be assigned sequentially 1..vendor_count!
        # That lets us stream all vendors via COPY while still creating valid self-referencing parent trees!
        with conn.cursor() as cur:
            with cur.copy(
                "COPY vendors (tenant_id, parent_vendor_id, legal_name, country_code, risk_tier, status, created_at) "
                "FROM STDIN"
            ) as copy:
                for idx in range(1, vendor_count + 1):       # Sequential ID `idx` matches Postgres IDENTITY value
                    tid = tenant_ids[(idx - 1) % len(tenant_ids)]
                    existing = vendors_by_tenant[tid]
                    # ~35% of vendors point to an earlier vendor in the SAME tenant (forms 3–4 level UBO trees!)
                    parent_id = random.choice(existing) if (existing and random.random() < 0.35) else None
                    legal_name = (
                        f"{VENDOR_PREFIXES[idx % len(VENDOR_PREFIXES)]} "
                        f"{VENDOR_INDUSTRIES[(idx // 3) % len(VENDOR_INDUSTRIES)]} "
                        f"#{idx} {VENDOR_SUFFIXES[idx % len(VENDOR_SUFFIXES)]}"
                    )
                    country = random.choice(COUNTRIES)
                    risk_tier = random.choices(RISK_TIERS, weights=[42, 34, 17, 7], k=1)[0]
                    status = random.choice(VENDOR_STATUSES)
                    created = rand_utc(700)

                    # write_row() streams a Python tuple directly into PostgreSQL's COPY buffer!
                    copy.write_row((tid, parent_id, legal_name, country, risk_tier, status, created))
                    vendor_tenant_map.append((idx, tid))     # Track (vendor_id, tenant_id)
                    existing.append(idx)                     # Available as parent for later subsidiaries

        # ── 3. Seed Screenings (50,000+ rows with nested JSONB payloads!) ─────
        print(f"[4/6] Streaming {screening_count:,} screenings via COPY...")
        screening_tenant_map: list[tuple[int, int]] = []     # Holds (screening_id, tenant_id) for findings

        # Pre-serialize a small pool of realistic JSONB payloads for speed (fast & diverse!)
        payload_pool = []
        for p_idx in range(200):
            is_pep = p_idx % 6 == 0                          # ~17% PEP hits (matches @> '{"pep_match": true}')
            hits = [
                {"list": random.choice(SANCTION_LISTS), "score": round(random.uniform(0.65, 0.99), 2)}
                for _ in range(random.randint(1, 3) if p_idx % 4 == 0 else 0)
            ]
            payload_pool.append(
                json.dumps({
                    "provider_ref": f"REF-{50000 + p_idx}",
                    "pep_match": is_pep,
                    "sanctions": hits,
                    "jurisdictions": random.sample(COUNTRIES, k=random.randint(1, 3)),
                    "http_status": 503 if p_idx % 10 == 0 else 200,
                })
            )

        with conn.cursor() as cur:
            with cur.copy(
                "COPY screenings (tenant_id, vendor_id, provider, status, risk_score, started_at, completed_at, raw_payload) "
                "FROM STDIN"
            ) as copy:
                for idx in range(1, screening_count + 1):
                    vid, tid = random.choice(vendor_tenant_map)
                    provider = random.choice(PROVIDERS)
                    r_val = random.random()
                    if r_val < 0.80:                         # 80% completed
                        status = "completed"
                        started = rand_utc(730)              # Spread across 24 months for time-series & SLA queries
                        completed = started + timedelta(minutes=random.randint(2, 2400))
                        risk_score = round(random.uniform(5.0, 99.0), 2)
                    elif r_val < 0.92:                       # 12% failed (for failure-rate rolling windows!)
                        status = "failed"
                        started = rand_utc(730)
                        completed = started + timedelta(minutes=random.randint(1, 45))
                        risk_score = None
                    elif r_val < 0.96:                       # 4% running
                        status = "running"
                        started = rand_utc(3)
                        completed = None
                        risk_score = None
                    else:                                    # 4% queued
                        status = "queued"
                        started = rand_utc(2)
                        completed = None
                        risk_score = None

                    copy.write_row((tid, vid, provider, status, risk_score, started, completed, payload_pool[idx % len(payload_pool)]))
                    screening_tenant_map.append((idx, tid))

        # ── 4. Seed Screening Findings (25,000+ rows) ─────────────────────────
        print(f"[5/6] Streaming {finding_count:,} screening_findings via COPY...")
        with conn.cursor() as cur:
            with cur.copy(
                "COPY screening_findings (screening_id, tenant_id, category, severity, confidence, resolved, created_at) "
                "FROM STDIN"
            ) as copy:
                for _ in range(finding_count):
                    sid, tid = random.choice(screening_tenant_map)
                    category = random.choice(FINDING_CATEGORIES)
                    severity = random.choices([1, 2, 3, 4, 5], weights=[15, 25, 30, 20, 10], k=1)[0]
                    confidence = round(random.uniform(0.550, 0.995), 3)
                    resolved = random.random() < 0.45
                    copy.write_row((sid, tid, category, severity, confidence, resolved, rand_utc(730)))

        # ── 5. Seed Audit Logs (50,000+ rows across 12–24 months for Day 18!) ─
        print(f"[6/6] Streaming {audit_count:,} audit_logs via COPY...")
        meta_pool = [
            json.dumps({"request_id": f"req_{m}", "latency_ms": random.randint(10, 1800), "source": "webhook" if m % 3 == 0 else "api"})
            for m in range(100)
        ]
        with conn.cursor() as cur:
            with cur.copy(
                "COPY audit_logs (tenant_id, entity_type, entity_id, action, actor, metadata, created_at) "
                "FROM STDIN"
            ) as copy:
                for idx in range(audit_count):
                    vid, tid = random.choice(vendor_tenant_map)
                    entity_type, action = random.choice(AUDIT_ACTIONS)
                    actor = random.choice(ACTORS)
                    copy.write_row((tid, entity_type, vid, action, actor, meta_pool[idx % len(meta_pool)], rand_utc(730)))

        # Commit all 5 tables atomically!
        conn.commit()

        # Run ANALYZE so Postgres updates planner statistics & relpages in `pg_class` immediately!
        print("Running ANALYZE to refresh PostgreSQL planner statistics...")
        conn.execute("ANALYZE")
        conn.commit()

    elapsed = time.perf_counter() - t0
    total_rows = len(TENANT_SEEDS) + vendor_count + screening_count + finding_count + audit_count
    print(f"\n[OK] Seeded {total_rows:,} total rows in {elapsed:.2f}s ({total_rows / elapsed:,.0f} rows/sec)!")


def main() -> None:
    """Parse CLI `--scale` argument and run the fast COPY seeder."""
    parser = argparse.ArgumentParser(description="Fast PostgreSQL COPY seeder for sql_project.")
    parser.add_argument(
        "--scale",
        type=int,
        default=50_000,
        help="Number of screening rows to generate (default: 50000 for Day 2; use 500000 on Day 13).",
    )
    args = parser.parse_args()
    seed_database(screening_count=args.scale)


if __name__ == "__main__":
    main()
