-- ============================================================================
-- File: oracle/04_merge_batch2.sql
-- Target: Oracle Database Free (FREEPDB1)
-- Purpose: Incremental MERGE INTO for batch_2 (ai_models & valid api_sessions)
-- ============================================================================

-- 1. MERGE AI_MODELS (updates model_id=2 price, inserts model_id=11 deepseek-r1)
MERGE INTO ai_models tgt
USING (
    SELECT 2  AS model_id, 'claude-haiku-4-5'     AS model_slug, 'Anthropic' AS provider,
           'TEXT' AS modality, 0.000600 AS cost_per_1k_tokens, 0 AS is_deprecated FROM dual
    UNION ALL
    SELECT 9, 'llama-3.1-70b-legacy', 'Meta', 'TEXT', 0.000900, 1 FROM dual
    UNION ALL
    SELECT 11, 'deepseek-r1', 'DeepSeek', 'CODE', 0.000550, 0 FROM dual
) src
ON (tgt.model_id = src.model_id)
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


-- 2. MERGE API_SESSIONS (valid new sessions 301..303; excludes duplicate 300 & orphan dev 9999)
MERGE INTO api_sessions tgt
USING (
    SELECT 301 AS session_id, 1  AS developer_id,
           TO_TIMESTAMP('2026-12-01 09:15:00', 'YYYY-MM-DD HH24:MI:SS') AS session_started_at,
           'python' AS client_sdk, 'COMPLETED' AS status FROM dual
    UNION ALL
    SELECT 302, 5,
           TO_TIMESTAMP('2026-12-01 10:20:00', 'YYYY-MM-DD HH24:MI:SS'),
           'cli', 'COMPLETED' FROM dual
    UNION ALL
    SELECT 303, 12,
           TO_TIMESTAMP('2026-12-02 14:05:00', 'YYYY-MM-DD HH24:MI:SS'),
           'node', 'RATE_LIMITED' FROM dual
) src
ON (tgt.session_id = src.session_id)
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

COMMIT;
