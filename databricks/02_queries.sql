-- ============================================================================
-- File: databricks/02_queries.sql
-- Target: Databricks Free Edition (Spark SQL / Photon)
-- Purpose: 5 Comparative Business Queries (Databricks SQL Dialect)
-- ============================================================================

USE CATALOG workspace;
USE SCHEMA dbms_study;

-- Q1: Multi-Table Join & Revenue Rollup by Plan Tier & Modality
-- Difference: Native BOOLEAN filter (is_deprecated = FALSE) instead of = 0
SELECT
    d.plan_tier,
    m.modality,
    COUNT(DISTINCT s.session_id)               AS total_sessions,
    COUNT(c.call_id)                           AS total_calls,
    SUM(c.prompt_tokens + c.completion_tokens) AS total_tokens,
    ROUND(SUM(c.billed_cost_usd), 4)           AS total_spend_usd
FROM developers d
INNER JOIN api_sessions s    ON d.developer_id = s.developer_id
INNER JOIN inference_calls c ON s.session_id   = c.session_id
INNER JOIN ai_models m       ON c.model_id     = m.model_id
WHERE m.is_deprecated = FALSE
GROUP BY d.plan_tier, m.modality
ORDER BY d.plan_tier ASC, total_spend_usd DESC;


-- Q2: Anti-Join — Active AI Models with Zero Inference Calls
-- Difference: Native BOOLEAN predicate (is_deprecated = FALSE)
SELECT
    m.model_id,
    m.model_slug,
    m.provider,
    m.modality,
    m.cost_per_1k_tokens
FROM ai_models m
LEFT JOIN inference_calls c ON m.model_id = c.model_id
WHERE c.call_id IS NULL
  AND m.is_deprecated = FALSE
ORDER BY m.model_id;


-- Q3: Window Function Ranking — Top 3 Highest-Spending Developers per Plan Tier
-- Difference: COALESCE() instead of Oracle-specific NVL()
WITH developer_spend AS (
    SELECT
        d.developer_id,
        d.handle,
        d.plan_tier,
        COUNT(c.call_id) AS call_count,
        ROUND(COALESCE(SUM(c.billed_cost_usd), 0), 4) AS total_spend_usd
    FROM developers d
    LEFT JOIN api_sessions s    ON d.developer_id = s.developer_id
    LEFT JOIN inference_calls c ON s.session_id   = c.session_id
    GROUP BY d.developer_id, d.handle, d.plan_tier
),
ranked_developers AS (
    SELECT
        plan_tier,
        handle,
        call_count,
        total_spend_usd,
        DENSE_RANK() OVER (
            PARTITION BY plan_tier
            ORDER BY total_spend_usd DESC, developer_id ASC
        ) AS tier_rank
    FROM developer_spend
)
SELECT
    plan_tier,
    tier_rank,
    handle,
    call_count,
    total_spend_usd
FROM ranked_developers
WHERE tier_rank <= 3
ORDER BY plan_tier, tier_rank, handle;


-- Q4: Time-Series Month-over-Month Spend & Latency Trend
-- Difference: DATE_TRUNC('MONTH', ts) and DATE_FORMAT(..., 'yyyy-MM')
WITH monthly_metrics AS (
    SELECT
        DATE_TRUNC('MONTH', s.session_started_at) AS month_start,
        COUNT(c.call_id)                          AS call_count,
        ROUND(AVG(c.latency_ms), 1)               AS avg_latency_ms,
        ROUND(SUM(c.billed_cost_usd), 4)          AS monthly_spend_usd
    FROM api_sessions s
    INNER JOIN inference_calls c ON s.session_id = c.session_id
    GROUP BY DATE_TRUNC('MONTH', s.session_started_at)
)
SELECT
    DATE_FORMAT(month_start, 'yyyy-MM') AS billing_month,
    call_count,
    avg_latency_ms,
    monthly_spend_usd,
    LAG(monthly_spend_usd) OVER (ORDER BY month_start) AS prev_month_spend_usd,
    ROUND(
        ((monthly_spend_usd - LAG(monthly_spend_usd) OVER (ORDER BY month_start))
        / NULLIF(LAG(monthly_spend_usd) OVER (ORDER BY month_start), 0)) * 100,
        2
    ) AS mom_growth_pct
FROM monthly_metrics
ORDER BY month_start;


-- Q5 (Parity-Safe): Conditional Aggregation & String Aggregation by Client SDK
WITH sdk_providers AS (
    SELECT
        s.client_sdk,
        ARRAY_JOIN(ARRAY_SORT(COLLECT_SET(m.provider)), ', ') AS active_providers
    FROM api_sessions s
    INNER JOIN inference_calls c ON s.session_id = c.session_id
    INNER JOIN ai_models m       ON c.model_id   = m.model_id
    GROUP BY s.client_sdk
)
SELECT
    s.client_sdk,
    COUNT(DISTINCT s.session_id) AS total_sessions,
    SUM(CASE WHEN s.status = 'COMPLETED'    THEN 1 ELSE 0 END) AS completed_sessions,
    SUM(CASE WHEN s.status = 'RATE_LIMITED' THEN 1 ELSE 0 END) AS rate_limited_sessions,
    SUM(CASE WHEN s.status = 'FAILED'       THEN 1 ELSE 0 END) AS failed_sessions,
    ROUND(
        100.0 * SUM(CASE WHEN s.status = 'RATE_LIMITED' THEN 1 ELSE 0 END) / COUNT(*),
        2
    ) AS rate_limit_pct,
    MAX(p.active_providers) AS active_providers
FROM api_sessions s
LEFT JOIN sdk_providers p ON s.client_sdk = p.client_sdk
GROUP BY s.client_sdk
ORDER BY total_sessions DESC
LIMIT 5;
