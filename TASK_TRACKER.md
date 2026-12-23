# TASK_TRACKER.md — MiniERP Healthcare SQL Server

Status values: `NOT_STARTED | IN_PROGRESS | IMPLEMENTED | VERIFIED | FAILED | BLOCKED`

| ID | Task | Priority | Status | Evidence |
|---|---|---|---|---|
| M-01 | Audit repo, git status, toolchain (.NET 8/10, Docker, SQL Server) | P0 | VERIFIED | Baseline output recorded |
| M-02 | Create branch `feature/healthcare-sqlserver` | P0 | VERIFIED | `git branch` |
| M-03 | Baseline build & 224 Oracle unit/contract tests | P0 | VERIFIED | 224/224 passed, 0 failed |
| M-04 | SQL Server 2022 schema (23 tables, PK/FK/UK/CHECK/ROWVERSION/indexes) | P0 | VERIFIED | `sql/sqlserver/01_schema.sql`, 23 tables confirmed |
| M-05 | SQL Server views & stored procs (FEFO, idempotency, transfer, recall, SoD) | P0 | VERIFIED | `sql/sqlserver/02_views_and_procedures.sql` |
| M-06 | Synthetic seed data with PBKDF2 SHA-256 users & FEFO lots | P0 | VERIFIED | `sql/sqlserver/03_seed.sql` |
| M-07 | Runnable T-SQL query showcase (JOIN, HAVING, CTE, Window, Pagination) | P0 | VERIFIED | `sql/sqlserver/04_query_showcase.sql` executed cleanly |
| M-08 | C# Dapper + SqlClient module (`/api/healthcare/*`) preserving Oracle | P0 | VERIFIED | `src/Healthcare/*`, 0 warnings build |
| M-09 | Visual Studio solution (`MiniERP.sln`) & `launchSettings.json` | P0 | VERIFIED | Classic `.sln` builds cleanly; GUI launch blocked on Linux |
| M-10 | Real SQL Server 2022 integration tests (Scenarios 1-6, 11) | P0 | VERIFIED | 8/8 passed on real SQL Server 2022 |
| M-11 | Real SQL Server 2022 Backup & Restore test (Scenario 12) | P0 | VERIFIED | 914 pages backed up (0.308s), restored (0.113s), exact row counts match |
| M-12 | Docker Compose for SQL Server 2022 (`docker-compose.sqlserver.yml`) | P1 | IMPLEMENTED | Loopback-only DB port, healthchecks |
| M-13 | Visual Studio GUI validation on Windows | P1 | BLOCKED | Execution host is Linux; CLI validated |
| M-14 | Dashboard UI update for `/api/healthcare/*` routes | P1 | NOT_STARTED | Deferred for follow-up PR |
| M-15 | 120-question interview bank & 20 coding exercises | P1 | NOT_STARTED | Ready for next iteration |
