-- ============================================================================
-- File: databricks/03_integrity_tests.sql
-- Target: Databricks Free Edition (Unity Catalog + Delta Lake)
-- Purpose: 4 Data-Integrity Constraint Tests + Delta Table Restore
-- ============================================================================

USE CATALOG workspace;
USE SCHEMA dbms_study;

-- TEST 1: Duplicate Primary Key (developer_id = 1 already exists)
-- Expected: SUCCEEDS in Delta Lake (PK is informational metadata, not enforced on write)
INSERT INTO developers (developer_id, handle, email, plan_tier, created_at)
VALUES (1, 'dup_handle_test', 'dup_test@example.com', 'FREE', CURRENT_TIMESTAMP());


-- TEST 2: Orphan Foreign Key (developer_id = 99999 does not exist in developers)
-- Expected: SUCCEEDS in Delta Lake (FK is informational metadata, not enforced on write)
INSERT INTO api_sessions (session_id, developer_id, session_started_at, client_sdk, status)
VALUES (99901, 99999, CURRENT_TIMESTAMP(), 'python', 'COMPLETED');


-- TEST 3: CHECK Constraint Violation (latency_ms = -50 violates chk_calls_latency)
-- Expected: FAILS with DELTA_VIOLATE_CONSTRAINT_WITH_VALUES
INSERT INTO inference_calls (session_id, model_id, prompt_tokens, completion_tokens, latency_ms, billed_cost_usd)
VALUES (1, 1, 100, 50, -50, 0.000450);


-- TEST 4: NOT NULL Constraint Violation (NULL email violates NOT NULL on developers.email)
-- Expected: FAILS with DELTA_NOT_NULL_VIOLATION (or NOT NULL constraint violation)
INSERT INTO developers (handle, email, plan_tier, created_at)
VALUES ('null_email_test', NULL, 'PRO', CURRENT_TIMESTAMP());
