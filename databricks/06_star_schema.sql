-- ============================================================================
-- File: databricks/05_star_schema.sql
-- Target: Databricks Free Edition (Unity Catalog + Delta Lake)
-- Purpose: Dimensional Star Schema Redesign from 3NF Telemetry Tables
-- ============================================================================

USE CATALOG workspace;
USE SCHEMA dbms_study;

-- 1. DIM_DEVELOPER (denormalized developer attributes + lifetime spend segment)
CREATE OR REPLACE TABLE dim_developer
TBLPROPERTIES ('delta.feature.allowColumnDefaults' = 'supported')
AS
WITH dev_totals AS (
    SELECT
        s.developer_id,
        COUNT(DISTINCT s.session_id) AS lifetime_sessions,
        COUNT(c.call_id)             AS lifetime_calls,
        COALESCE(SUM(c.billed_cost_usd), CAST(0 AS DECIMAL(12,6))) AS lifetime_spend_usd
    FROM api_sessions s
    LEFT JOIN inference_calls c ON s.session_id = c.session_id
    GROUP BY s.developer_id
)
SELECT
    d.developer_id                                   AS developer_key,
    d.developer_id,
    d.handle,
    d.email,
    d.plan_tier,
    d.created_at                                     AS registered_at,
    COALESCE(t.lifetime_sessions, 0)                 AS lifetime_sessions,
    COALESCE(t.lifetime_calls, 0)                    AS lifetime_calls,
    COALESCE(t.lifetime_spend_usd, CAST(0 AS DECIMAL(12,6))) AS lifetime_spend_usd,
    CASE
        WHEN COALESCE(t.lifetime_spend_usd, 0) >= 1.00 THEN 'HIGH_SPEND'
        WHEN COALESCE(t.lifetime_spend_usd, 0) >  0.00 THEN 'ACTIVE_SPEND'
        ELSE 'ZERO_SPEND'
    END                                              AS spend_segment
FROM developers d
LEFT JOIN dev_totals t ON d.developer_id = t.developer_id;

-- 2. DIM_MODEL (denormalized model metadata + pricing & deprecation flags)
CREATE OR REPLACE TABLE dim_model 
TBLPROPERTIES ('delta.feature.allowColumnDefaults' = 'supported')
AS
SELECT
    m.model_id                                       AS model_key,
    m.model_id,
    m.model_slug,
    m.provider,
    m.modality,
    m.cost_per_1k_tokens,
    m.is_deprecated,
    CASE
        WHEN m.is_deprecated THEN 'DEPRECATED'
        WHEN m.cost_per_1k_tokens >= 0.005000 THEN 'PREMIUM_RATE'
        WHEN m.cost_per_1k_tokens >= 0.001000 THEN 'STANDARD_RATE'
        ELSE 'LOW_COST_RATE'
    END                                              AS pricing_tier
FROM ai_models m;

-- 3. DIM_DATE (calendar dimension covering session dates)
CREATE OR REPLACE TABLE dim_date AS
WITH date_spine AS (
    SELECT EXPLODE(
        SEQUENCE(DATE '2026-01-01', DATE '2026-12-31', INTERVAL 1 DAY)
    ) AS full_date
)
SELECT
    CAST(DATE_FORMAT(full_date, 'yyyyMMdd') AS INT)  AS date_key,
    full_date,
    YEAR(full_date)                                  AS calendar_year,
    QUARTER(full_date)                               AS calendar_quarter,
    MONTH(full_date)                                 AS month_num,
    DATE_FORMAT(full_date, 'MMMM')                   AS month_name,
    DATE_FORMAT(full_date, 'yyyy-MM')                AS year_month,
    DAYOFMONTH(full_date)                            AS day_of_month,
    DAYOFWEEK(full_date)                             AS day_of_week_num,
    DATE_FORMAT(full_date, 'EEEE')                   AS day_name,
    CASE
        WHEN DAYOFWEEK(full_date) IN (1, 7) THEN TRUE
        ELSE FALSE
    END                                              AS is_weekend
FROM date_spine;

-- 4. FACT_INFERENCE_CALLS (grain: 1 row per inference call, enriched with session context)
CREATE OR REPLACE TABLE fact_inference_calls AS
SELECT
    c.call_id                                        AS inference_key,
    CAST(DATE_FORMAT(s.session_started_at, 'yyyyMMdd') AS INT) AS date_key,
    s.developer_id                                   AS developer_key,
    c.model_id                                       AS model_key,
    c.session_id,
    s.client_sdk,
    s.status                                         AS session_status,
    s.session_started_at,
    c.prompt_tokens,
    c.completion_tokens,
    (c.prompt_tokens + c.completion_tokens)          AS total_tokens,
    c.latency_ms,
    c.billed_cost_usd
FROM inference_calls c
INNER JOIN api_sessions s ON c.session_id = s.session_id;

-- ============================================================================
-- Analytical Queries Against the Star Schema
-- ============================================================================

-- Star Query A: Spend, Tokens, and Latency by Plan Tier, Modality, and SDK
-- (Single fact scan + 2 dimension joins; session attributes already on fact)
SELECT
    dd.plan_tier,
    dm.modality,
    f.client_sdk,
    COUNT(*)                                         AS inference_count,
    SUM(f.total_tokens)                              AS total_tokens,
    ROUND(AVG(f.latency_ms), 1)                      AS avg_latency_ms,
    ROUND(SUM(f.billed_cost_usd), 4)                 AS total_billed_usd
FROM fact_inference_calls f
INNER JOIN dim_developer dd ON f.developer_key = dd.developer_key
INNER JOIN dim_model dm     ON f.model_key     = dm.model_key
WHERE dm.is_deprecated = FALSE
  AND f.session_status = 'COMPLETED'
GROUP BY dd.plan_tier, dm.modality, f.client_sdk
ORDER BY dd.plan_tier, total_billed_usd DESC;

-- Star Query B: Weekly Spend & Weekend vs. Weekday Usage via dim_date
SELECT
    dt.year_month,
    dt.is_weekend,
    COUNT(*)                                         AS inference_count,
    ROUND(SUM(f.billed_cost_usd), 4)                 AS total_billed_usd
FROM fact_inference_calls f
INNER JOIN dim_date dt ON f.date_key = dt.date_key
GROUP BY dt.year_month, dt.is_weekend
ORDER BY dt.year_month, dt.is_weekend;