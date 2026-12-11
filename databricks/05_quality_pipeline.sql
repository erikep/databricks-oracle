-- ============================================================================
-- File: databricks/04_quality_pipeline.sql
-- Target: Databricks Free Edition (Unity Catalog + Delta Lake)
-- Purpose: Bronze -> Quarantine -> Silver Quality Pipeline & RELY Optimizer Test
-- ============================================================================

USE CATALOG workspace;
USE SCHEMA dbms_study;

-- ============================================================================
-- PART A: Bronze Staging & Quarantine Audit Tables
-- ============================================================================

-- 1. Land raw batch_2 delta file into a Bronze staging table (no PK/FK blocks)
CREATE OR REPLACE TABLE bronze_api_sessions_delta AS
SELECT
    CAST(session_id AS BIGINT)              AS session_id,
    CAST(developer_id AS BIGINT)            AS developer_id,
    CAST(session_started_at AS TIMESTAMP)   AS session_started_at,
    client_sdk,
    status,
    CURRENT_TIMESTAMP()                     AS ingested_at
FROM read_files(
    '/Volumes/workspace/dbms_study/raw_data/api_sessions_delta.csv',
    format => 'csv',
    header => true
);

-- 2. Create Quarantine table to capture rejected rows with diagnostic reasons
CREATE OR REPLACE TABLE quarantine_api_sessions (
    session_id          BIGINT,
    developer_id        BIGINT,
    session_started_at  TIMESTAMP,
    client_sdk          STRING,
    status              STRING,
    rejection_reason    STRING,
    quarantined_at      TIMESTAMP
)
USING DELTA;

-- 3. Classify every incoming Bronze row against Silver rules
CREATE OR REPLACE TEMP VIEW classified_sessions_delta AS
SELECT
    b.*,
    CASE
        WHEN s.session_id IS NOT NULL
            THEN 'DUPLICATE_PK: session_id already exists in Silver api_sessions'
        WHEN d.developer_id IS NULL
            THEN 'ORPHAN_FK: developer_id not found in Silver developers'
        WHEN b.client_sdk NOT IN ('python', 'node', 'cli')
            THEN 'CHECK_FAIL: invalid client_sdk'
        WHEN b.status NOT IN ('COMPLETED', 'RATE_LIMITED', 'FAILED')
            THEN 'CHECK_FAIL: invalid status'
        ELSE 'VALID'
    END AS validation_status
FROM bronze_api_sessions_delta b
LEFT JOIN api_sessions s ON b.session_id   = s.session_id
LEFT JOIN developers d   ON b.developer_id = d.developer_id;

-- 4. Route invalid rows to Quarantine (captures session_id=300 & developer_id=9999)
INSERT INTO quarantine_api_sessions
SELECT
    session_id,
    developer_id,
    session_started_at,
    client_sdk,
    status,
    validation_status AS rejection_reason,
    CURRENT_TIMESTAMP() AS quarantined_at
FROM classified_sessions_delta
WHERE validation_status <> 'VALID';

-- Inspect quarantined records (expect 2 rows: session 300 & session 304)
SELECT session_id, developer_id, rejection_reason
FROM quarantine_api_sessions
ORDER BY session_id;


-- 5. Merge ONLY validated rows into Silver api_sessions
MERGE INTO api_sessions AS tgt
USING (
    SELECT
        session_id,
        developer_id,
        session_started_at,
        client_sdk,
        status
    FROM classified_sessions_delta
    WHERE validation_status = 'VALID'
) AS src
ON tgt.session_id = src.session_id
WHEN MATCHED THEN
    UPDATE SET
        tgt.developer_id       = src.developer_id,
        tgt.session_started_at = src.session_started_at,
        tgt.client_sdk         = src.client_sdk,
        tgt.status             = src.status
WHEN NOT MATCHED THEN
    INSERT (session_id, developer_id, session_started_at, client_sdk, status)
    VALUES (src.session_id, src.developer_id, src.session_started_at,
            src.client_sdk, src.status);


-- ============================================================================
-- PART B: Unity Catalog NORELY vs. RELY Query Optimizer Experiment
-- ============================================================================

-- 6. Baseline EXPLAIN plan while PK/FK constraints are NORELY (default)
-- Notice: Databricks scans BOTH api_sessions AND developers to verify the inner join
EXPLAIN FORMATTED
SELECT
    s.client_sdk,
    COUNT(s.session_id) AS session_count
FROM api_sessions s
INNER JOIN developers d ON s.developer_id = d.developer_id
GROUP BY s.client_sdk;

-- 7. Upgrade PK/FK constraints to RELY now that our pipeline guarantees integrity
ALTER TABLE developers DROP CONSTRAINT IF EXISTS pk_developers;
ALTER TABLE developers ADD CONSTRAINT pk_developers PRIMARY KEY (developer_id) RELY;

ALTER TABLE api_sessions DROP CONSTRAINT IF EXISTS fk_sessions_developer;
ALTER TABLE api_sessions ADD CONSTRAINT fk_sessions_developer
    FOREIGN KEY (developer_id) REFERENCES developers (developer_id) RELY;

-- 8. Re-run EXPLAIN FORMATTED with RELY enabled
-- Compare the physical plan: Catalyst can prune the redundant join to developers
-- because every non-null developer_id in api_sessions is trusted to match 1 PK row.
EXPLAIN FORMATTED
SELECT
    s.client_sdk,
    COUNT(s.session_id) AS session_count
FROM api_sessions s
INNER JOIN developers d ON s.developer_id = d.developer_id
GROUP BY s.client_sdk;
