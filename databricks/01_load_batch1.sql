USE CATALOG workspace;
USE SCHEMA dbms_study;

TRUNCATE TABLE inference_calls;
TRUNCATE TABLE api_sessions;
TRUNCATE TABLE ai_models;
TRUNCATE TABLE developers;

-- 1. DEVELOPERS
INSERT INTO developers (developer_id, handle, email, plan_tier, created_at)
SELECT
    CAST(developer_id AS BIGINT),
    handle,
    email,
    plan_tier,
    CAST(created_at AS TIMESTAMP)
FROM read_files('/Volumes/workspace/dbms_study/raw_data/developers.csv', format => 'csv', header => true);

-- 2. AI_MODELS (Cast 0/1 integer from CSV into native Databricks BOOLEAN)
INSERT INTO ai_models (model_id, model_slug, provider, modality, cost_per_1k_tokens, is_deprecated)
SELECT
    CAST(model_id AS BIGINT),
    model_slug,
    provider,
    modality,
    CAST(cost_per_1k_tokens AS DECIMAL(10,6)),
    CAST(CAST(is_deprecated AS INT) AS BOOLEAN)
FROM read_files('/Volumes/workspace/dbms_study/raw_data/ai_models.csv', format => 'csv', header => true);

-- 3. API_SESSIONS
INSERT INTO api_sessions (session_id, developer_id, session_started_at, client_sdk, status)
SELECT
    CAST(session_id AS BIGINT),
    CAST(developer_id AS BIGINT),
    CAST(session_started_at AS TIMESTAMP),
    client_sdk,
    status
FROM read_files('/Volumes/workspace/dbms_study/raw_data/api_sessions.csv', format => 'csv', header => true);

-- 4. INFERENCE_CALLS
INSERT INTO inference_calls (call_id, session_id, model_id, prompt_tokens, completion_tokens, latency_ms, billed_cost_usd)
SELECT
    CAST(call_id AS BIGINT),
    CAST(session_id AS BIGINT),
    CAST(model_id AS BIGINT),
    CAST(prompt_tokens AS INT),
    CAST(completion_tokens AS INT),
    CAST(latency_ms AS INT),
    CAST(billed_cost_usd AS DECIMAL(12,6))
FROM read_files('/Volumes/workspace/dbms_study/raw_data/inference_calls.csv', format => 'csv', header => true);
