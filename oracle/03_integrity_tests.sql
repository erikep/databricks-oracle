-- ============================================================================
-- File: oracle/03_integrity_tests.sql
-- Target: Oracle Database Free (FREEPDB1)
-- Purpose: 4 Data-Integrity Constraint Tests + Cleanup
-- ============================================================================

WHENEVER SQLERROR CONTINUE;

-- TEST 1: Duplicate Primary Key (developer_id = 1 already exists in batch_1)
-- Expected: ORA-00001 (unique constraint DBMS_STUDY.PK_DEVELOPERS violated)
INSERT INTO developers (developer_id, handle, email, plan_tier, created_at)
VALUES (1, 'dup_handle_test', 'dup_test@example.com', 'FREE', CURRENT_TIMESTAMP);


-- TEST 2: Orphan Foreign Key (developer_id = 99999 does not exist in DEVELOPERS)
-- Expected: ORA-02291 (integrity constraint DBMS_STUDY.FK_SESSIONS_DEVELOPER violated - parent key not found)
INSERT INTO api_sessions (session_id, developer_id, session_started_at, client_sdk, status)
VALUES (99901, 99999, CURRENT_TIMESTAMP, 'python', 'COMPLETED');


-- TEST 3: CHECK Constraint Violation (latency_ms = -50 violates chk_calls_latency > 0)
-- Expected: ORA-02290 (check constraint DBMS_STUDY.CHK_CALLS_LATENCY violated)
INSERT INTO inference_calls (session_id, model_id, prompt_tokens, completion_tokens, latency_ms, billed_cost_usd)
VALUES (1, 1, 100, 50, -50, 0.000450);


-- TEST 4: NOT NULL Constraint Violation (NULL email violates NOT NULL on DEVELOPERS.EMAIL)
-- Expected: ORA-01400 (cannot insert NULL into ("DBMS_STUDY"."DEVELOPERS"."EMAIL"))
INSERT INTO developers (handle, email, plan_tier, created_at)
VALUES ('null_email_test', NULL, 'PRO', CURRENT_TIMESTAMP);


-- Reset any uncommitted changes and restore clean baseline state
ROLLBACK;
