-- Verify model_id=2 updated price, model_id=11 inserted, and sessions now at 303 rows
SELECT model_id, model_slug, cost_per_1k_tokens
FROM ai_models
WHERE model_id IN (2, 9, 11)
ORDER BY model_id;

SELECT COUNT(*) AS total_sessions, MAX(session_id) AS max_session_id
FROM api_sessions;
