SELECT 'developers'      AS table_name, COUNT(*) AS row_count, 0 AS checksum FROM developers
UNION ALL
SELECT 'ai_models'       AS table_name, COUNT(*) AS row_count, SUM(cost_per_1k_tokens) AS checksum FROM ai_models
UNION ALL
SELECT 'api_sessions'    AS table_name, COUNT(*) AS row_count, 0 AS checksum FROM api_sessions
UNION ALL
SELECT 'inference_calls' AS table_name, COUNT(*) AS row_count, SUM(billed_cost_usd) AS checksum FROM inference_calls;

-- Both systems should report exact row counts (100, 10, 300, 1000) and identical billed_cost_usd sums down to the sixth decimal place.