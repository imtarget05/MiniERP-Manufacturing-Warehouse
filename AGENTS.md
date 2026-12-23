# AGENTS.md — MiniERP Healthcare Inventory (SQL Server Upgrade)

## Repository Positioning
- **Target**: Healthcare-oriented portfolio simulation — Medical Inventory & Hospital Supply Management System.
- **Branch**: `feature/healthcare-sqlserver` (do NOT merge to `main` without human approval).
- **Important**: Existing Oracle support (`src/Services/ErpDbService*.cs`, `sql/00..11_*.sql`) MUST remain intact and passing.

## Build & Test Commands
```bash
# Restore & build (matches CI warnings-as-errors gate)
dotnet build MiniERP.sln -c Release -p:TreatWarningsAsErrors=true -p:NuGetAudit=false

# Existing Oracle unit & contract tests (no DB required)
ConnectionStrings__OracleDb='User Id=probe;Password=probe;Data Source=127.0.0.1:1/FREEPDB1;Pooling=true;Min Pool Size=1;' \
  dotnet test tests/MiniERP.Api.Tests/MiniERP.Api.Tests.csproj -c Release \
  --filter "Category!=Integration&Category!=SqlServerIntegration"

# Real SQL Server 2022 integration tests (disposable DB only!)
MINIERP_TEST_SQLSERVER_DSN='Server=127.0.0.1,1433;Database=MiniERP_Healthcare;User Id=sa;Password=<DEV_PW>;TrustServerCertificate=True;Encrypt=True;' \
  dotnet test tests/MiniERP.Api.Tests/MiniERP.Api.Tests.csproj -c Release \
  --filter "Category=SqlServerIntegration"
```

## Database Rules
- Never touch production databases or use real patient data.
- `sql/sqlserver/01_schema.sql` enables `SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;` (required for `PERSISTED` computed columns & filtered indexes under `sqlcmd`).
- Never commit secrets or production credentials.
