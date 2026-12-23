# HANDOFF.md — Resume Guide

## Current State
- **MiniERP (`feature/healthcare-sqlserver`)**: P0 SQL Server 2022 backend core is **implemented & verified** against real SQL Server 2022 (`23` tables, `3` views, `5` stored procedures, PBKDF2 seed, `/api/healthcare/*` Dapper API, classic `MiniERP.sln`, `8/8` real SQL Server integration tests, `224/224` Oracle unit/contract tests passing, backup & restore verified).
- **Health Tracker (`feature/dotnet-healthcare-api`)**: `services/healthcare-dotnet-api/` ASP.NET Core 8 + EF Core + SQL Server 2022 module added with unique filtered index anti-double-booking, `RowVersion` optimistic concurrency, BMI tracking, ownership check, and xUnit tests.

## Recommended Next Steps
1. Extend `dashboard/` UI to consume `/api/healthcare/*` endpoints with Vietnamese labels and responsive states.
2. Add GitHub Actions job spinning up SQL Server 2022 service container to run `Category=SqlServerIntegration`.
3. Add `docs/interview/` (120 Vietnamese Q&A grounded in actual files) and `docs/recruitment/` (CV bullets mapped to verified evidence).
4. Open PR from `feature/healthcare-sqlserver` -> `main` (do not auto-merge).
