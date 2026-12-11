-- ============================================================================
-- File: databricks/04_merge_batch2.sql
-- Target: Databricks Free Edition (Unity Catalog + Delta Lake)
-- Purpose: Incremental MERGE INTO for batch_2 from Unity Catalog Volume
-- ============================================================================

USE CATALOG workspace;
USE SCHEMA dbms_study;

-- 1. MERGE AI_MODELS from CSV in Volume
MERGE INTO ai_models AS tgt
USING (
    SELECT
        CAST(model_id AS BIGINT)             AS model_id,
        model_slug,
        provider,
        modality,
        CAST(cost_per_1k_tokens AS DECIMAL(10,6)) AS cost_per_1k_tokens,
        CAST(CAST(is_deprecated AS INT) AS BOOLEAN) AS is_deprecated
    FROM read_files('/Volumes/workspace/dbms_study/raw_data/batch_2/ai_models_delta.csv', format => 'csv', header => true)
) AS src
ON tgt.model_id = src.model_id
WHEN MATCHED THEN
    UPDATE SET
        tgt.model_slug         = src.model_slug,
        tgt.provider           = src.provider,
        tgt.modality           = src.modality,
        tgt.cost_per_1k_tokens = src.cost_per_1k_tokens,
        tgt.is_deprecated      = src.is_deprecated
WHEN NOT MATCHED THEN
    INSERT (model_id, model_slug, provider, modality, cost_per_1k_tokens, is_deprecated)
    VALUES (src.model_id, src.model_slug, src.provider, src.modality,
            src.cost_per_1k_tokens, src.is_deprecated);


-- 2. MERGE VALID API_SESSIONS (filters out session_id = 300 duplicate & developer_id = 9999 orphan)
MERGE INTO api_sessions AS tgt
USING (
    SELECT
        CAST(s.session_id AS BIGINT)       AS session_id,
        CAST(s.developer_id AS BIGINT)     AS developer_id,
        CAST(s.session_started_at AS TIMESTAMP) AS session_started_at,
        s.client_sdk,
        s.status
    FROM read_files('/Volumes/workspace/dbms_study/raw_data/batch_2/api_sessions_delta.csv', format => 'csv', header => true) AS s
    INNER JOIN developers AS d
        ON CAST(s.developer_id AS BIGINT) = d.developer_id
    WHERE CAST(s.session_id AS BIGINT) > 300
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
