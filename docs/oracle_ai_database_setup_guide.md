# Oracle AI Database Setup Guide (macOS)

This document outlines the steps used to provision the local **Oracle AI Database Free** environment on macOS using **Docker Desktop** and **Oracle SQLcl**.

---

## 1. Prerequisites

* **Docker Desktop** installed and running on macOS (with at least 4 GB RAM allocated).
* **Homebrew** installed for CLI package management.

---

## 2. Pull & Run the Oracle Database Container

1. **Pull the official Oracle AI Database Free image:**

   ```bash
   docker pull container-registry.oracle.com/database/free:latest
   ```

2. **Start the container with persistent storage and port forwarding:**

   ```bash
   docker run -d \
     --name oracle-free \
     -p 1521:1521 \
     -e ORACLE_PWD=final-project-615 \
     -v oracle-free-data:/opt/oracle/oradata \
     container-registry.oracle.com/database/free:latest
   ```

   * `-p 1521:1521` maps the Oracle listener port to `localhost`.
   * `-e ORACLE_PWD=...` sets the administrative password for `SYS`, `SYSTEM`, and `PDBADMIN`.
   * `-v oracle-free-data:/opt/oracle/oradata` persists database files across container restarts.

3. **Verify initialization:**
   Monitor the container logs until `DATABASE IS READY TO USE!` appears:

   ```bash
   docker logs -f oracle-free
   ```

---

## 3. Install Oracle SQLcl on macOS

1. **Install SQLcl via Homebrew:**

   ```bash
   brew install sqlcl
   ```

   *(Note: Homebrew links the binary as `sqlcl` under `/opt/homebrew/bin/sqlcl`. Ensure a Java 17+ runtime such as `openjdk@21` is installed if prompted.)*

2. **Verify installation:**

   ```bash
   sqlcl -V
   ```

---

## 4. Provision the Project Schema User (`DBMS_STUDY`)

Rather than creating project objects under `SYS`, create a dedicated user inside the `FREEPDB1` pluggable database:

1. **Connect to `FREEPDB1` as `SYSDBA`:**

   ```bash
   sqlcl sys/\"final-project-615\"@localhost:1521/FREEPDB1 as sysdba
   ```

2. **Create the project user and grant required privileges:**

   ```sql
   CREATE USER dbms_study IDENTIFIED BY StudyPass123
     DEFAULT TABLESPACE users
     QUOTA UNLIMITED ON users;

   GRANT CONNECT, RESOURCE, CREATE VIEW, CREATE MATERIALIZED VIEW TO dbms_study;
   ```

---

## 5. Daily Connection & Container Management

* **Connect directly to the project schema:**

  ```bash
  sqlcl dbms_study/StudyPass123@localhost:1521/FREEPDB1
  ```

* **Verify active user and pluggable database container:**

  ```sql
  SHOW USER;
  SHOW CON_NAME;
  ```

* **Stop and restart the container between work sessions:**

  ```bash
  docker stop oracle-free
  docker start oracle-free
  ```
  
## 6. Table Creation Confirmation

The script begins with DROP TABLE ... CASCADE CONSTRAINTS PURGE so you can re-run it cleanly anytime; table or view error warnings from the first run are normal.

```sql
SELECT table_name, constraint_name, constraint_type, status
FROM user_constraints
WHERE table_name IN ('DEVELOPERS', 'AI_MODELS', 'API_SESSIONS', 'INFERENCE_CALLS')
ORDER BY table_name, constraint_type;
```
