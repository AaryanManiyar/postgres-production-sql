-- ============================================================================
-- DAY 1 NEGATIVE CONSTRAINT TESTS (Written in PL/pgSQL — PostgreSQL's built-in
-- procedural SQL language).
--
-- What is `DO $$ ... END $$;`?
--   - `DO` runs an anonymous one-off code block without saving a stored function.
--   - `$$ ... $$` is "dollar-quoting" (wraps the code block so you don't have
--     to escape single quotes inside).
--   - Default language is `LANGUAGE plpgsql`, which adds DECLARE variables,
--     RAISE NOTICE messages, and EXCEPTION error catching to plain SQL.
--
-- How to run this file anytime you add a new DO $$ test:
--   1. VS Code Terminal:  python scripts\run_sql.py sql\01_test_constraints.sql
--   2. pgAdmin 4:         Query Tool -> paste/open -> F5 -> check "Messages" tab
--   3. psql CLI:          psql -U postgres -d sql_project -f sql/01_test_constraints.sql
-- ============================================================================

-- TEST 1: risk_score = 150 must be REJECTED by CHECK (risk_score BETWEEN 0 AND 100)
DO $$
DECLARE
    v_tenant_id BIGINT;  -- Variable to hold an existing tenant ID
    v_vendor_id BIGINT;  -- Variable to hold an existing vendor ID
BEGIN
    SELECT id, tenant_id INTO v_vendor_id, v_tenant_id FROM vendors LIMIT 1; -- Grab any valid vendor
    INSERT INTO screenings (tenant_id, vendor_id, provider, status, risk_score)
    VALUES (v_tenant_id, v_vendor_id, 'dow_jones', 'completed', 150.00);     -- Invalid! > 100
    RAISE EXCEPTION 'TEST 1 FAILED: Postgres allowed risk_score = 150!';     -- Should never reach here
EXCEPTION
    WHEN check_violation THEN                                                -- SQLSTATE 23514
        RAISE NOTICE 'PASS Test 1: CHECK constraint rejected risk_score = 150';
END $$;

-- TEST 2: completed_at < started_at must be REJECTED by chk_screening_time_order
DO $$
DECLARE
    v_tenant_id BIGINT;  -- Variable to hold an existing tenant ID
    v_vendor_id BIGINT;  -- Variable to hold an existing vendor ID
BEGIN
    SELECT id, tenant_id INTO v_vendor_id, v_tenant_id FROM vendors LIMIT 1; -- Grab any valid vendor
    INSERT INTO screenings (tenant_id, vendor_id, provider, status, started_at, completed_at)
    VALUES (v_tenant_id, v_vendor_id, 'dnb', 'completed', NOW(), NOW() - INTERVAL '2 hours'); -- Invalid! Finished before start
    RAISE EXCEPTION 'TEST 2 FAILED: Postgres allowed completed_at < started_at!';
EXCEPTION
    WHEN check_violation THEN                                                -- SQLSTATE 23514
        RAISE NOTICE 'PASS Test 2: CHECK constraint rejected completed_at < started_at';
END $$;

-- TEST 3: Non-existent tenant_id = 999999 must be REJECTED by FOREIGN KEY constraint
DO $$
BEGIN
    INSERT INTO vendors (tenant_id, legal_name, country_code)
    VALUES (999999, 'Ghost Supplier GmbH', 'DE');                            -- Invalid! Tenant 999999 doesn't exist
    RAISE EXCEPTION 'TEST 3 FAILED: Postgres allowed orphan tenant_id!';
EXCEPTION
    WHEN foreign_key_violation THEN                                          -- SQLSTATE 23503
        RAISE NOTICE 'PASS Test 3: FOREIGN KEY constraint rejected non-existent tenant_id = 999999';
END $$;

-- TEST 4: Duplicate (tenant_id, legal_name) must be REJECTED by UNIQUE constraint
DO $$
DECLARE
    v_tenant_id  BIGINT; -- Existing tenant ID
    v_legal_name TEXT;   -- Existing vendor legal name inside that same tenant
BEGIN
    SELECT tenant_id, legal_name INTO v_tenant_id, v_legal_name FROM vendors LIMIT 1; -- Pick an existing vendor
    INSERT INTO vendors (tenant_id, legal_name, country_code)
    VALUES (v_tenant_id, v_legal_name, 'DE');                                -- Invalid! Duplicate inside same tenant
    RAISE EXCEPTION 'TEST 4 FAILED: Postgres allowed duplicate vendor name in same tenant!';
EXCEPTION
    WHEN unique_violation THEN                                               -- SQLSTATE 23505
        RAISE NOTICE 'PASS Test 4: UNIQUE constraint rejected duplicate (tenant_id, legal_name)';
END $$;

-- TEST 5: Lowercase country_code ('de') must be REJECTED by regex CHECK (^[A-Z]{2}$)
DO $$
DECLARE
    v_tenant_id BIGINT; -- Existing tenant ID
BEGIN
    SELECT id INTO v_tenant_id FROM tenants LIMIT 1;                         -- Pick any valid tenant
    INSERT INTO vendors (tenant_id, legal_name, country_code)
    VALUES (v_tenant_id, 'Bad Country Code Corp', 'de');                     -- Invalid! Lowercase 'de' fails regex
    RAISE EXCEPTION 'TEST 5 FAILED: Postgres allowed lowercase country_code!';
EXCEPTION
    WHEN check_violation THEN                                                -- SQLSTATE 23514
        RAISE NOTICE 'PASS Test 5: Regex CHECK rejected lowercase country_code = de';
END $$;

-- TEST 6: Vendor pointing to itself as parent_vendor_id must be REJECTED by chk_vendor_not_own_parent
DO $$
DECLARE
    v_vendor_id BIGINT; -- Existing vendor ID
BEGIN
    SELECT id INTO v_vendor_id FROM vendors LIMIT 1;                         -- Grab any valid vendor
    UPDATE vendors SET parent_vendor_id = v_vendor_id WHERE id = v_vendor_id; -- Invalid! Self-referencing loop
    RAISE EXCEPTION 'TEST 6 FAILED: Postgres allowed vendor to be its own parent!';
EXCEPTION
    WHEN check_violation THEN                                                -- SQLSTATE 23514
        RAISE NOTICE 'PASS Test 6: CHECK rejected self-parent loop (parent_vendor_id = id)';
END $$;

-- TEST 7: Deleting a tenant that still owns vendors must be REJECTED by ON DELETE RESTRICT
DO $$
DECLARE
    v_tenant_id BIGINT; -- A tenant that owns at least 1 vendor
BEGIN
    SELECT tenant_id INTO v_tenant_id FROM vendors LIMIT 1;                  -- Pick a tenant that has vendors
    DELETE FROM tenants WHERE id = v_tenant_id;                              -- Invalid! Blocked by ON DELETE RESTRICT
    RAISE EXCEPTION 'TEST 7 FAILED: Postgres allowed deleting a tenant with active vendors!';
EXCEPTION
    WHEN restrict_violation THEN                                             -- SQLSTATE 23001 (ON DELETE RESTRICT raises restrict_violation!)
        RAISE NOTICE 'PASS Test 7: ON DELETE RESTRICT blocked deleting tenant with existing vendors';
END $$;

-- ============================================================================
-- YOUR TURN! Try writing TEST 8 below (e.g., severity = 9 on screening_findings
-- OR invalid provider = 'google' on screenings) and run:
--   python scripts\run_sql.py sql\01_test_constraints.sql
--
-- Common PL/pgSQL EXCEPTION names you can catch:
--   check_violation         (CHECK failed — SQLSTATE 23514)
--   foreign_key_violation   (FK missing parent / NO ACTION — SQLSTATE 23503)
--   restrict_violation      (ON DELETE RESTRICT blocked — SQLSTATE 23001)
--   unique_violation        (UNIQUE or PRIMARY KEY duplicate — SQLSTATE 23505)
--   not_null_violation      (NULL inserted into NOT NULL column — SQLSTATE 23502)
--   numeric_value_out_of_range (exceeded NUMERIC(precision, scale) — SQLSTATE 22003)
-- ============================================================================

-- TEST 8: severity = 9 must be REJECTED by CHECK (severity BETWEEN 1 AND 5)
DO $$
DECLARE
    v_screening_id BIGINT; -- Existing screening ID
    v_tenant_id    BIGINT; -- Matching tenant ID
BEGIN
    SELECT id, tenant_id INTO v_screening_id, v_tenant_id FROM screenings LIMIT 1;
    INSERT INTO screening_findings (screening_id, tenant_id, category, severity, confidence)
    VALUES (v_screening_id, v_tenant_id, 'sanctions', 9, 0.900); -- Invalid! severity must be 1..5
    RAISE EXCEPTION 'TEST 8 FAILED: Postgres allowed severity = 9!';
EXCEPTION
    WHEN check_violation THEN                                    -- SQLSTATE 23514
        RAISE NOTICE 'PASS Test 8: CHECK constraint rejected severity = 9!';
END $$;

-- TEST 9: confidence = 90 must be REJECTED by NUMERIC(4, 3) data type (max 9.999)
DO $$
DECLARE
    v_screening_id BIGINT; -- Existing screening ID
    v_tenant_id    BIGINT; -- Matching tenant ID
BEGIN
    SELECT id, tenant_id INTO v_screening_id, v_tenant_id FROM screenings LIMIT 1;
    INSERT INTO screening_findings (screening_id, tenant_id, category, severity, confidence)
    VALUES (v_screening_id, v_tenant_id, 'sanctions', 3, 90);    -- Invalid! 90 overflows NUMERIC(4, 3) (only 1 digit before decimal)
    RAISE EXCEPTION 'TEST 9 FAILED: Postgres allowed confidence = 90 in NUMERIC(4, 3)!';
EXCEPTION
    WHEN numeric_value_out_of_range THEN                         -- SQLSTATE 22003 (caught at data-type step before CHECK!)
        RAISE NOTICE 'PASS Test 9: NUMERIC(4, 3) rejected overflow confidence = 90';
END $$;
