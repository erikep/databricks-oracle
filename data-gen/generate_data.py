"""
File: data_gen/generate_data.py
Purpose: Deterministically generate batch_1 (baseline) and batch_2 (incremental + dirty)
         CSV datasets for the 4-table AI Developer Tools & API Telemetry schema.
"""

import csv
import os
import random
from datetime import datetime, timedelta
from decimal import Decimal, ROUND_HALF_UP
from faker import Faker

# Lock seeds for 100% deterministic output
SEED = 42
random.seed(SEED)
fake = Faker()
Faker.seed(SEED)

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
BATCH1_DIR = os.path.join(BASE_DIR, "output", "batch_1")
BATCH2_DIR = os.path.join(BASE_DIR, "output", "batch_2")
os.makedirs(BATCH1_DIR, exist_ok=True)
os.makedirs(BATCH2_DIR, exist_ok=True)

START_DATE = datetime(2026, 9, 1, 0, 0, 0)
END_DATE = datetime(2026, 11, 30, 23, 59, 59)


def random_timestamp(start: datetime, end: datetime) -> str:
    delta = end - start
    sec = random.randint(0, int(delta.total_seconds()))
    return (start + timedelta(seconds=sec)).strftime("%Y-%m-%d %H:%M:%S")


def write_csv(filepath: str, fieldnames: list[str], rows: list[dict]) -> None:
    with open(filepath, mode="w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)
    print(f"Wrote {len(rows):>4} rows -> {filepath}")


def generate_batch_1():
    # 1. DEVELOPERS (100 rows)
    plan_tiers = ["FREE", "PRO", "ENTERPRISE"]
    plan_weights = [0.55, 0.30, 0.15]
    used_handles = set()
    used_emails = set()
    developers = []

    for dev_id in range(1, 101):
        while True:
            handle = f"{fake.user_name()}_{dev_id}"[:50]
            email = f"dev{dev_id}_{fake.free_email()}"[:150]
            if handle not in used_handles and email not in used_emails:
                used_handles.add(handle)
                used_emails.add(email)
                break

        developers.append({
            "developer_id": dev_id,
            "handle": handle,
            "email": email,
            "plan_tier": random.choices(plan_tiers, weights=plan_weights, k=1)[0],
            "created_at": random_timestamp(datetime(2026, 1, 1), START_DATE),
        })

    # 2. AI_MODELS (10 rows; model_id 10 intentionally has 0 calls for anti-join tests)
    models_catalog = [
        (1, "claude-sonnet-4-6", "Anthropic", "TEXT", "0.003000", 0),
        (2, "claude-haiku-4-5", "Anthropic", "TEXT", "0.000800", 0),
        (3, "claude-opus-4-6", "Anthropic", "CODE", "0.015000", 0),
        (4, "gpt-4o", "OpenAI", "TEXT", "0.002500", 0),
        (5, "o3-mini", "OpenAI", "CODE", "0.001100", 0),
        (6, "text-embedding-3-large", "OpenAI", "EMBEDDING", "0.000130", 0),
        (7, "gemini-2.5-pro", "Google", "TEXT", "0.001250", 0),
        (8, "gemini-2.5-flash", "Google", "CODE", "0.000150", 0),
        (9, "llama-3.1-70b-legacy", "Meta", "TEXT", "0.000900", 1),  # deprecated
        (10, "embed-multilingual-v3", "Cohere", "EMBEDDING", "0.000100", 0),  # unused
    ]
    ai_models = [
        {
            "model_id": m[0],
            "model_slug": m[1],
            "provider": m[2],
            "modality": m[3],
            "cost_per_1k_tokens": m[4],
            "is_deprecated": m[5],
        }
        for m in models_catalog
    ]

    # 3. API_SESSIONS (300 rows across developers 1..92; devs 93..100 have 0 sessions)
    sdks = ["python", "node", "cli"]
    statuses = ["COMPLETED", "RATE_LIMITED", "FAILED"]
    status_weights = [0.82, 0.11, 0.07]
    api_sessions = []

    for sess_id in range(1, 301):
        dev_id = random.randint(1, 92)
        api_sessions.append({
            "session_id": sess_id,
            "developer_id": dev_id,
            "session_started_at": random_timestamp(START_DATE, END_DATE),
            "client_sdk": random.choices(sdks, weights=[0.55, 0.30, 0.15], k=1)[0],
            "status": random.choices(statuses, weights=status_weights, k=1)[0],
        })

    # 4. INFERENCE_CALLS (1,000 rows across active models 1..9)
    model_lookup = {m["model_id"]: m for m in ai_models}
    inference_calls = []

    for call_id in range(1, 1001):
        sess_id = random.randint(1, 300)
        model_id = random.randint(1, 9)
        model = model_lookup[model_id]

        prompt_tokens = random.randint(50, 4000)
        completion_tokens = 0 if model["modality"] == "EMBEDDING" else random.randint(20, 2500)
        latency_ms = random.randint(85, 4200)

        total_tokens = Decimal(prompt_tokens + completion_tokens)
        rate = Decimal(model["cost_per_1k_tokens"])
        billed = ((total_tokens / Decimal("1000")) * rate).quantize(
            Decimal("0.000001"), rounding=ROUND_HALF_UP
        )

        inference_calls.append({
            "call_id": call_id,
            "session_id": sess_id,
            "model_id": model_id,
            "prompt_tokens": prompt_tokens,
            "completion_tokens": completion_tokens,
            "latency_ms": latency_ms,
            "billed_cost_usd": f"{billed:.6f}",
        })

    write_csv(os.path.join(BATCH1_DIR, "developers.csv"),
              ["developer_id", "handle", "email", "plan_tier", "created_at"], developers)
    write_csv(os.path.join(BATCH1_DIR, "ai_models.csv"),
              ["model_id", "model_slug", "provider", "modality", "cost_per_1k_tokens", "is_deprecated"], ai_models)
    write_csv(os.path.join(BATCH1_DIR, "api_sessions.csv"),
              ["session_id", "developer_id", "session_started_at", "client_sdk", "status"], api_sessions)
    write_csv(os.path.join(BATCH1_DIR, "inference_calls.csv"),
              ["call_id", "session_id", "model_id", "prompt_tokens", "completion_tokens", "latency_ms", "billed_cost_usd"],
              inference_calls)


def generate_batch_2():
    """
    Generates incremental updates + new rows for Phase 5 (MERGE) and
    intentional PK/FK anomalies for Phase 6 (Databricks Quarantine Pipeline).
    """
    # Updated pricing/deprecation on existing models + 1 brand-new model
    ai_models_delta = [
        {"model_id": 2, "model_slug": "claude-haiku-4-5", "provider": "Anthropic",
         "modality": "TEXT", "cost_per_1k_tokens": "0.000600", "is_deprecated": 0},  # price drop
        {"model_id": 9, "model_slug": "llama-3.1-70b-legacy", "provider": "Meta",
         "modality": "TEXT", "cost_per_1k_tokens": "0.000900", "is_deprecated": 1},
        {"model_id": 11, "model_slug": "deepseek-r1", "provider": "DeepSeek",
         "modality": "CODE", "cost_per_1k_tokens": "0.000550", "is_deprecated": 0},  # new model
    ]

    # Mix of valid new sessions (301..305), 1 duplicate PK (300), and 1 orphan FK (dev 9999)
    api_sessions_delta = [
        {"session_id": 301, "developer_id": 1, "session_started_at": "2026-12-01 09:15:00",
         "client_sdk": "python", "status": "COMPLETED"},
        {"session_id": 302, "developer_id": 5, "session_started_at": "2026-12-01 10:20:00",
         "client_sdk": "cli", "status": "COMPLETED"},
        {"session_id": 303, "developer_id": 12, "session_started_at": "2026-12-02 14:05:00",
         "client_sdk": "node", "status": "RATE_LIMITED"},
        {"session_id": 300, "developer_id": 2, "session_started_at": "2026-12-02 15:00:00",
         "client_sdk": "python", "status": "COMPLETED"},  # Duplicate PK for quarantine test
        {"session_id": 304, "developer_id": 9999, "session_started_at": "2026-12-03 11:30:00",
         "client_sdk": "python", "status": "FAILED"},     # Orphan FK for quarantine test
    ]

    write_csv(os.path.join(BATCH2_DIR, "ai_models_delta.csv"),
              ["model_id", "model_slug", "provider", "modality", "cost_per_1k_tokens", "is_deprecated"],
              ai_models_delta)
    write_csv(os.path.join(BATCH2_DIR, "api_sessions_delta.csv"),
              ["session_id", "developer_id", "session_started_at", "client_sdk", "status"],
              api_sessions_delta)


if __name__ == "__main__":
    generate_batch_1()
    generate_batch_2()
    print("\nDataset generation complete.")
