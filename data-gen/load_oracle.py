"""
File: data_gen/load_oracle.py
Purpose: Load batch_1 CSVs into Oracle Database Free (FREEPDB1).
"""

import csv
import os
import getpass
import oracledb

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
BATCH1_DIR = os.path.join(BASE_DIR, "output", "batch_1")

password = getpass.getpass("Enter Oracle password for dbms_study: ")
conn = oracledb.connect(user="dbms_study", password=password, dsn="localhost:1521/FREEPDB1")
cur = conn.cursor()

# Clear existing rows in child-to-parent order
for tbl in ["inference_calls", "api_sessions", "ai_models", "developers"]:
    cur.execute(f"DELETE FROM {tbl}")

def load_csv(filename):
    with open(os.path.join(BATCH1_DIR, filename), mode="r", encoding="utf-8") as f:
        return list(csv.DictReader(f))

# 1. DEVELOPERS
devs = load_csv("developers.csv")
cur.executemany(
    """INSERT INTO developers (developer_id, handle, email, plan_tier, created_at)
       VALUES (:1, :2, :3, :4, TO_TIMESTAMP(:5, 'YYYY-MM-DD HH24:MI:SS'))""",
    [(int(r["developer_id"]), r["handle"], r["email"], r["plan_tier"], r["created_at"]) for r in devs]
)

# 2. AI_MODELS
models = load_csv("ai_models.csv")
cur.executemany(
    """INSERT INTO ai_models (model_id, model_slug, provider, modality, cost_per_1k_tokens, is_deprecated)
       VALUES (:1, :2, :3, :4, :5, :6)""",
    [(int(r["model_id"]), r["model_slug"], r["provider"], r["modality"],
      float(r["cost_per_1k_tokens"]), int(r["is_deprecated"])) for r in models]
)

# 3. API_SESSIONS
sessions = load_csv("api_sessions.csv")
cur.executemany(
    """INSERT INTO api_sessions (session_id, developer_id, session_started_at, client_sdk, status)
       VALUES (:1, :2, TO_TIMESTAMP(:3, 'YYYY-MM-DD HH24:MI:SS'), :4, :5)""",
    [(int(r["session_id"]), int(r["developer_id"]), r["session_started_at"],
      r["client_sdk"], r["status"]) for r in sessions]
)

# 4. INFERENCE_CALLS
calls = load_csv("inference_calls.csv")
cur.executemany(
    """INSERT INTO inference_calls
       (call_id, session_id, model_id, prompt_tokens, completion_tokens, latency_ms, billed_cost_usd)
       VALUES (:1, :2, :3, :4, :5, :6, :7)""",
    [(int(r["call_id"]), int(r["session_id"]), int(r["model_id"]),
      int(r["prompt_tokens"]), int(r["completion_tokens"]),
      int(r["latency_ms"]), float(r["billed_cost_usd"])) for r in calls]
)

conn.commit()
print("Oracle batch_1 load committed successfully.")
cur.close()
conn.close()
