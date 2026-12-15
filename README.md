# From Oracle to Databricks: A Comparative Study of Database Design, SQL, and Data Integrity

[![Oracle Database Free](https://img.shields.io/badge/Oracle-Database%20Free-F80000?logo=oracle&logoColor=white)](https://www.oracle.com/database/free/)
[![Databricks Free Edition](https://img.shields.io/badge/Databricks-Free%20Edition-FF3621?logo=databricks&logoColor=white)](https://www.databricks.com/learn/free-edition)
[![Python 3.10+](https://img.shields.io/badge/Python-3.10%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)

A reproducible, hands-on comparative study implementing an identical 4-table relational model—**Developer AI Use Telemetry**—across **Oracle Database Free (OLTP)** and **Databricks Free Edition (Unity Catalog + Delta Lake)**.

This repository houses all DDL scripts, deterministic Python data generators, cross-dialect SQL queries, constraint enforcement experiments, incremental `MERGE` pipelines, data-quality quarantine logic, and dimensional Star Schema transformations referenced in the project writeup.

---

## Repository Structure

```text
databricks-oracle/
├── data-gen/
│   ├── generate_data.py          # Deterministic Faker script (seed=42) for batch_1 & batch_2
│   ├── load_oracle.py            # Thin-mode Python oracledb loader into FREEPDB1
│   └── output/
│       ├── batch_1/              # Baseline CSVs (100 devs, 10 models, 300 sessions, 1,000 calls)
│       └── batch_2/              # Incremental delta CSVs + intentional PK/FK anomalies
├── oracle/
│   ├── 01_schema.sql             # 3NF DDL with enforced PK, FK, UNIQUE, CHECK, & FK indexes
│   ├── 02_queries.sql            # 5 comparative business queries (Oracle SQL dialect)
│   ├── 03_integrity_tests.sql    # 4 constraint violation tests + ROLLBACK recovery
│   └── 04_merge_batch2.sql       # Incremental MERGE INTO upsert script
├── databricks/
│   ├── 01_schema.sql             # Unity Catalog DDL + ALTER TABLE CHECK + TBLPROPERTIES
│   ├── 01b_load_batch1.sql       # Volume ingestion via read_files() with explicit type casting
│   ├── 02_queries.sql            # 5 comparative business queries (Spark SQL dialect)
│   ├── 03_integrity_tests.sql    # 4 constraint tests + Delta RESTORE TABLE time-travel
│   ├── 04_merge_batch2.sql       # Incremental MERGE INTO directly from Unity Catalog Volume
│   ├── 04_quality_pipeline.sql   # Bronze -> Quarantine -> Silver MERGE + RELY optimizer test
│   └── 05_star_schema.sql        # Gold dimensional Star Schema + analytical queries
└── docs/
    ├── results_matrix.md         # Comprehensive DDL, SQL dialect, & integrity comparison matrix
    └── final_report.pdf          # High-level project writeup
```

---

## Logical 3NF Data Model

The study models an AI developer platform tracking developers, LLM catalog pricing, SDK sessions, and individual inference calls:

```text
+-------------------+       +-------------------+       +-------------------+
|    DEVELOPERS     |       |   API_SESSIONS    |       |  INFERENCE_CALLS  |
+-------------------+       +-------------------+       +-------------------+
| PK developer_id   |<---+  | PK session_id     |<---+  | PK call_id        |
| UQ handle         |    +--| FK developer_id   |    +--| FK session_id     |
| UQ email          |       |    session_started|    +--| FK model_id       |
|    plan_tier      |       |    client_sdk     |    |  |    prompt_tokens  |
|    created_at     |       |    status         |    |  |    completion_tok |
+-------------------+       +-------------------+    |  |    latency_ms     |
                                                     |  |    billed_cost_usd|
                            +-------------------+    |  +-------------------+
                            |     AI_MODELS     |    |
                            +-------------------+    |
                            | PK model_id       |<---+
                            | UQ model_slug     |
                            |    provider       |
                            |    modality       |
                            |    cost_per_1k    |
                            |    is_deprecated  |
                            +-------------------+
```

### Intentional Modeling & Dataset Edge Cases

* **Historical Price Preservation:** `INFERENCE_CALLS.billed_cost_usd` records the exact cost at call execution time, isolating historical billing records from future price changes in `AI_MODELS.cost_per_1k_tokens`.
* **Built-In Anti-Join Edge Cases:** `model_id = 10` (`embed-multilingual-v3`) is intentionally generated with zero inference calls, and `developer_id` `93..100` have zero sessions, ensuring `LEFT JOIN ... WHERE IS NULL` queries return verifiable records.
* **Boolean Representation:** `AI_MODELS.is_deprecated` tests `NUMBER(1) CHECK (is_deprecated IN (0, 1))` in Oracle against native `BOOLEAN` (`TRUE`/`FALSE`) in Databricks.

---

## Deterministic Data Generation (`batch_1` & `batch_2`)

To guarantee 100% input parity across both database engines, `data-gen/generate_data.py` locks Python's `random.seed(42)` and `Faker.seed(42)` to output deterministic CSV datasets:

1. **Baseline Dataset (`output/batch_1/`):**
   * `developers.csv`: **100 rows** (`FREE`, `PRO`, `ENTERPRISE` tiers; unique handles and emails).
   * `ai_models.csv`: **10 rows** across Anthropic, OpenAI, Google, Meta, and Cohere (`TEXT`, `CODE`, `EMBEDDING` modalities).
   * `api_sessions.csv`: **300 rows** (`python`, `node`, `cli` SDKs; `COMPLETED`, `RATE_LIMITED`, `FAILED` statuses).
   * `inference_calls.csv`: **1,000 rows** with `Decimal` half-up rounding to 6 decimal places for `billed_cost_usd`.
2. **Incremental & Dirty Delta Dataset (`output/batch_2/`):**
   * `ai_models_delta.csv`: Updates `claude-haiku-4-5` (`model_id = 2`) pricing from `$0.000800` to `$0.000600` per 1k tokens and introduces `deepseek-r1` (`model_id = 11`).
   * `api_sessions_delta.csv`: Contains 3 valid new sessions (`session_id` `301`–`303`), 1 intentional duplicate primary key (`session_id = 300`), and 1 intentional orphan foreign key (`session_id = 304` referencing non-existent `developer_id = 9999`).

---

## Reproducible Setup & Execution Guide

### 1. Oracle Database Free (macOS Container + SQLcl)

1. Start the Oracle Database Free container and connect specifically to the pluggable database (`FREEPDB1`, not `CDB$ROOT`):

   ```bash
   sqlcl dbms_study/<password>@localhost:1521/FREEPDB1
   ```

2. Build the 3NF schema, constraints, and explicit foreign-key indexes:

   ```sql
   @oracle/01_schema.sql
   ```

3. Generate the deterministic CSVs and load `batch_1` via Python's thin-mode `oracledb` driver:

   ```bash
   uv run data-gen/generate_data.py
   uv run data-gen/load_oracle.py
   ```

4. Execute the comparative queries, integrity tests, and `batch_2` merge:

   ```sql
   @oracle/02_queries.sql
   @oracle/03_integrity_tests.sql
   @oracle/04_merge_batch2.sql
   ```

### 2. Databricks Free Edition (Unity Catalog + Delta Lake)

1. Run `databricks/01_schema.sql` in a Databricks SQL Notebook or SQL Editor to provision `workspace.dbms_study`, the managed Volume `/Volumes/workspace/dbms_study/raw_data`, and the four Delta tables.
2. Upload the CSV files from `data-gen/output/batch_1/` and `data-gen/output/batch_2/` into `/Volumes/workspace/dbms_study/raw_data/`.
3. Load `batch_1` via `databricks/01b_load_batch1.sql` and verify exact parity with Oracle using the cross-platform checksum query:

   ```sql
   SELECT 'developers'      AS table_name, COUNT(*) AS row_count, 0 AS checksum FROM developers
   UNION ALL
   SELECT 'ai_models'       AS table_name, COUNT(*) AS row_count, SUM(cost_per_1k_tokens) AS checksum FROM ai_models
   UNION ALL
   SELECT 'api_sessions'    AS table_name, COUNT(*) AS row_count, 0 AS checksum FROM api_sessions
   UNION ALL
   SELECT 'inference_calls' AS table_name, COUNT(*) AS row_count, SUM(billed_cost_usd) AS checksum FROM inference_calls;
   ```

4. Run `02_queries.sql` through `05_star_schema.sql` cell-by-cell in a Databricks SQL Notebook.

---

## Comparative Business Queries (`02_queries.sql`)

All five queries return identical row counts and metric values across both engines while highlighting SQL dialect differences:

| Query | Analytical / Relational Goal | Key SQL Constructs Tested | Dialect Translation Required |
| :--- | :--- | :--- | :--- |
| **Q1** | Revenue, token volume, & session rollup by `plan_tier` and `modality` | 4-table `INNER JOIN`, `GROUP BY`, `ROUND` | `is_deprecated = 0` (Oracle) vs. `is_deprecated = FALSE` (Databricks) |
| **Q2** | Active AI models with zero inference calls (`embed-multilingual-v3`) | Anti-join (`LEFT JOIN ... WHERE IS NULL`) | Boolean predicate syntax (`= 0` vs. `= FALSE`) |
| **Q3** | Top 3 highest-spending developers within each `plan_tier` | CTEs, `DENSE_RANK() OVER (PARTITION BY ...)` | `NVL(..., 0)` (Oracle) vs. `COALESCE(..., 0)` (Databricks); window syntax 100% portable |
| **Q4** | Month-over-month spend & latency growth rate | Time-series truncation, `LAG()` window offset, `NULLIF` | `TRUNC(ts, 'MM')` & `TO_CHAR(..., 'YYYY-MM')` vs. `DATE_TRUNC('MONTH', ts)` & `DATE_FORMAT(..., 'yyyy-MM')` |
| **Q5** | Session status ratios & distinct provider list per `client_sdk` | Conditional `CASE WHEN` aggregation, string aggregation | `LISTAGG(DISTINCT ...)` & `FETCH FIRST 5 ROWS ONLY` vs. `ARRAY_JOIN(ARRAY_SORT(COLLECT_SET(...)))` & `LIMIT 5` |

---

## Data Integrity & Optimizer Experiments (`03`–`05`)

### Phase 4: Write-Time Constraint Tests (`03_integrity_tests.sql`)

| Test Case | Oracle Database Free | Databricks (Unity Catalog + Delta) |
| :--- | :--- | :--- |
| **1. Duplicate PK** (`developer_id = 1`) | Blocked: `ORA-00001` (unique constraint violated) | **Allowed:** Succeeds (`PRIMARY KEY` is informational `NORELY` metadata) |
| **2. Orphan FK** (`developer_id = 99999`) | Blocked: `ORA-02291` (parent key not found) | **Allowed:** Succeeds (`FOREIGN KEY` is informational `NORELY` metadata) |
| **3. `CHECK` Violation** (`latency_ms = -50`) | Blocked: `ORA-02290` (check constraint violated) | **Blocked:** `DELTA_VIOLATE_CONSTRAINT_WITH_VALUES` |
| **4. `NOT NULL` Violation** (`NULL` email) | Blocked: `ORA-01400` (cannot insert NULL) | **Blocked:** `DELTA_NOT_NULL_VIOLATION` |
| **Cleanup / Recovery** | `ROLLBACK` (session transaction undo) | `RESTORE TABLE ... TO VERSION AS OF <n>` (Delta time travel) |

### Phase 6: Quarantine Pipeline & `RELY` Join Elimination (`04_quality_pipeline.sql`)

* **Bronze $\rightarrow$ Quarantine $\rightarrow$ Silver:** Rather than aborting an entire batch on one bad row, incoming `api_sessions_delta.csv` records are staged in `bronze_api_sessions_delta`, validated via `LEFT JOIN` rules, and routed into `quarantine_api_sessions` (`session_id = 300` flagged as `DUPLICATE_PK`; `session_id = 304` flagged as `ORPHAN_FK`) while valid rows (`301`–`303`) merge cleanly into Silver.
* **Unity Catalog `RELY` Experiment:** Upgrading validated PK/FK constraints from default `NORELY` to `RELY` allows Databricks' Catalyst optimizer (verified via `EXPLAIN FORMATTED`) to safely eliminate redundant joins to `developers` when projecting only `api_sessions` columns.

### Phase 7: Analytical Star Schema (`05_star_schema.sql`)

Reshapes the 3NF telemetry tables into a Gold dimensional model (`dim_developer`, `dim_model`, `dim_date`, and `fact_inference_calls`), denormalizing `client_sdk`, `session_status`, and `spend_segment` to reduce multi-hop joins for analytical queries.

---

## Implementation Notes & Known Limitations

### Troubleshooting Notes

* **Oracle Pluggable Database Routing:** Initial connections to `localhost:1521/FREE` connected to `CDB$ROOT` rather than the `FREEPDB1` pluggable database; all DDL and Python loader connections explicitly target `localhost:1521/FREEPDB1`.
* **Databricks SQL Editor Multi-Statement Display:** The SQL Editor UI renders only the final statement's result table in a multi-statement run and halts on the first constraint error—running queries and integrity tests in individual SQL Notebook cells preserves per-test outputs and error codes.
* **Delta Table Feature Propagation (`0AKDE`):** Creating `dim_developer` via `CREATE OR REPLACE TABLE ... AS SELECT` from a source table with column defaults requires declaring `TBLPROPERTIES ('delta.feature.allowColumnDefaults' = 'supported')` on the CTAS statement.

### Intentional Scope Boundaries

1. **No `UNIQUE` Validation in Phase 6:** Delta Lake lacks DDL `UNIQUE` constraints; Phase 6 checks duplicate `session_id` values during Bronze-to-Silver ingestion, but upstream deduplication for `handle`, `email`, and `model_slug` is omitted.
2. **No Cascading Deletes in Databricks:** Unlike Oracle's `ON DELETE CASCADE` on `INFERENCE_CALLS.session_id`, deleting parent sessions in Databricks requires explicit child-table cleanup.
3. **Single-Table Delta Coverage:** `batch_2` and the quarantine pipeline cover `AI_MODELS` and `API_SESSIONS`, omitting incremental `INFERENCE_CALLS` billing tolerance checks and `MERGE WITH SCHEMA EVOLUTION` tests.
4. **Static Star Schema Refresh & Small Scale:** `dim_developer.lifetime_spend_usd` is materialized at CTAS build time without incremental refresh triggers, and the 1,000-row baseline dataset demonstrates query plan structure (`EXPLAIN FORMATTED`) rather than large-scale I/O benchmarks.
