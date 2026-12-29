-- ============================================================================
-- DAY 1 (Jan 1, 2027) — 5-Table B2B SaaS Vendor & Compliance Schema
-- Database: sql_project (PostgreSQL 18)
--
-- How to read this file:
--   Every single line has a comment explaining WHY that data type, constraint,
--   or design choice is used in real production PostgreSQL databases.
-- ============================================================================

-- Enable pgcrypto extension (optional helper; gen_random_uuid() is built-in since PG 13)
-- We use BIGINT IDENTITY keys for fast joins & compact B-Tree indexes.

-- Drop tables in reverse dependency order so you can safely re-run this file during learning.
DROP TABLE IF EXISTS audit_logs CASCADE;           -- Drop audit_logs first (no other table references it)
DROP TABLE IF EXISTS screening_findings CASCADE;   -- Drop findings before screenings (FK points to screenings)
DROP TABLE IF EXISTS screenings CASCADE;           -- Drop screenings before vendors (FK points to vendors)
DROP TABLE IF EXISTS vendors CASCADE;              -- Drop vendors before tenants (FK points to tenants)
DROP TABLE IF EXISTS tenants CASCADE;              -- Drop root tenants table last

-- ============================================================================
-- TABLE 1: tenants (Enterprise SaaS customers using our compliance platform)
-- ============================================================================
CREATE TABLE tenants (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY, -- Auto-increment 64-bit integer PK (preferred over SERIAL in modern PG)
    name        TEXT NOT NULL UNIQUE,                            -- Company name; TEXT has no perf penalty vs VARCHAR in Postgres
    plan_tier   TEXT NOT NULL                                    -- Subscription tier for multi-tenant SaaS billing/features
                    CHECK (plan_tier IN ('starter', 'growth', 'enterprise')), -- Enforce only valid tier values at DB level
    region      TEXT NOT NULL                                    -- Data residency region (important for EU GDPR compliance!)
                    CHECK (region IN ('EU', 'IN', 'US', 'UK')),  -- Restrict region to supported cloud zones
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()               -- Always store UTC-aware TIMESTAMPTZ, never naive TIMESTAMP
);

-- ============================================================================
-- TABLE 2: vendors (Suppliers onboarded by each tenant; supports parent trees)
-- ============================================================================
CREATE TABLE vendors (
    id               BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY, -- Unique supplier identifier
    tenant_id        BIGINT NOT NULL                                  -- Every tenant-owned row carries tenant_id for multi-tenant isolation
                         REFERENCES tenants(id) ON DELETE RESTRICT,   -- Prevent deleting a tenant while it still has vendors
    parent_vendor_id BIGINT NULL                                      -- Self-referencing FK for corporate parent -> subsidiary UBO trees (Day 8!)
                         REFERENCES vendors(id) ON DELETE SET NULL,   -- If parent is removed, child survives with NULL parent instead of cascading delete
    legal_name       TEXT NOT NULL,                                   -- Registered legal name of the supplier
    country_code     CHAR(2) NOT NULL                                 -- ISO-3166 2-letter country code (e.g., 'DE', 'IN', 'US')
                         CHECK (country_code ~ '^[A-Z]{2}$'),         -- Regex CHECK guarantees exactly 2 uppercase ASCII letters
    risk_tier        TEXT NOT NULL DEFAULT 'medium'                   -- Current overall compliance risk classification
                         CHECK (risk_tier IN ('low', 'medium', 'high', 'critical')),
    status           TEXT NOT NULL DEFAULT 'pending'                  -- Current supplier onboarding lifecycle stage
                         CHECK (status IN ('pending', 'active', 'suspended', 'offboarded')),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),              -- Onboarding creation timestamp in UTC
    CONSTRAINT uq_vendors_tenant_name UNIQUE (tenant_id, legal_name), -- Same vendor name allowed in different tenants, unique within 1 tenant
    CONSTRAINT chk_vendor_not_own_parent CHECK (parent_vendor_id IS NULL OR parent_vendor_id <> id) -- Prevent direct self-loop
);

-- ============================================================================
-- TABLE 3: screenings (Third-party API compliance checks: Dow Jones, D&B, etc.)
-- ============================================================================
CREATE TABLE screenings (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,     -- Unique screening run ID
    tenant_id    BIGINT NOT NULL                                      -- Denormalized tenant_id speeds up tenant-scoped queries without extra joins
                     REFERENCES tenants(id) ON DELETE RESTRICT,       -- Must belong to a real tenant
    vendor_id    BIGINT NOT NULL                                      -- Vendor being screened
                     REFERENCES vendors(id) ON DELETE CASCADE,        -- Deleting a vendor removes its screening history cleanly
    provider     TEXT NOT NULL                                        -- External third-party screening API provider
                     CHECK (provider IN ('dow_jones', 'dnb', 'sayari', 'clearbit')),
    status       TEXT NOT NULL DEFAULT 'queued'                       -- Async API job lifecycle state
                     CHECK (status IN ('queued', 'running', 'completed', 'failed')),
    risk_score   NUMERIC(5, 2) NULL                                   -- Exact decimal (0.00 to 100.00); NUMERIC avoids floating-point rounding bugs
                     CHECK (risk_score IS NULL OR (risk_score >= 0 AND risk_score <= 100)),
    started_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),                  -- When API call / job began
    completed_at TIMESTAMPTZ NULL,                                    -- NULL while queued/running; populated once finished
    raw_payload  JSONB NOT NULL DEFAULT '{}'::jsonb,                  -- Binary JSON storing raw provider webhook response (Day 11 & Day 15 GIN!)
    CONSTRAINT chk_screening_time_order                               -- Cross-column CHECK guarantees timestamps are logically valid
        CHECK (completed_at IS NULL OR completed_at >= started_at)
);

-- ============================================================================
-- TABLE 4: screening_findings (Individual sanction/PEP/adverse-media hits)
-- ============================================================================
CREATE TABLE screening_findings (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,     -- Unique finding ID
    screening_id BIGINT NOT NULL                                      -- Parent screening run that produced this finding
                     REFERENCES screenings(id) ON DELETE CASCADE,     -- Deleting screening removes its findings
    tenant_id    BIGINT NOT NULL                                      -- Tenant scope for direct row-level / multi-tenant filtering
                     REFERENCES tenants(id) ON DELETE RESTRICT,
    category     TEXT NOT NULL                                        -- Compliance risk category
                     CHECK (category IN ('sanctions', 'pep', 'adverse_media', 'financial_distress', 'cyber_risk')),
    severity     SMALLINT NOT NULL                                    -- 1 (minor) to 5 (critical); SMALLINT uses only 2 bytes
                     CHECK (severity BETWEEN 1 AND 5),
    confidence   NUMERIC(4, 3) NOT NULL                               -- Match confidence 0.000 to 1.000 (e.g., 0.945)
                     CHECK (confidence >= 0 AND confidence <= 1),
    resolved     BOOLEAN NOT NULL DEFAULT FALSE,                      -- Whether compliance analyst reviewed & cleared this finding
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()                   -- Finding creation timestamp
);

-- ============================================================================
-- TABLE 5: audit_logs (Immutable compliance & webhook event trail)
-- ============================================================================
CREATE TABLE audit_logs (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,      -- Monotonic audit event ID
    tenant_id   BIGINT NOT NULL                                       -- Tenant whose resource changed
                    REFERENCES tenants(id) ON DELETE RESTRICT,
    entity_type TEXT NOT NULL                                         -- What object was acted upon
                    CHECK (entity_type IN ('vendor', 'screening', 'finding', 'webhook', 'user')),
    entity_id   BIGINT NOT NULL,                                      -- ID of that object (polymorphic reference, no FK)
    action      TEXT NOT NULL,                                        -- Verb describing event (e.g., 'vendor.created', 'webhook.received')
    actor       TEXT NOT NULL,                                        -- Email or service name (e.g., 'system:dow_jones_worker')
    metadata    JSONB NOT NULL DEFAULT '{}'::jsonb,                   -- Flexible extra context (IP, latency_ms, HTTP status, diff)
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()                    -- Exact UTC event time (will be partitioned by month on Day 18!)
);
