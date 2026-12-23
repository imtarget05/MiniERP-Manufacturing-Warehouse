# TEST_EVIDENCE.md — MiniERP Healthcare SQL Server

All results below were executed directly in this session against real runtimes (no fabricated results).

## Environment
- OS: Linux (Ubuntu 24.04)
- .NET SDKs: `8.0.134`, `10.0.115`
- Database: `mcr.microsoft.com/mssql/server:2022-latest` (Docker 29.10.0, disposable loopback container `127.0.0.1:1433`)
- Branch: `feature/healthcare-sqlserver`

## 1. Baseline & Regression — Existing Oracle Unit/Contract Suite
- Command:
  ```bash
  ConnectionStrings__OracleDb='User Id=probe;Password=probe;Data Source=127.0.0.1:1/FREEPDB1;Pooling=true;Min Pool Size=1;' \
    dotnet test tests/MiniERP.Api.Tests/MiniERP.Api.Tests.csproj -c Release \
    --filter "Category!=Integration&Category!=SqlServerIntegration" --nologo --verbosity minimal
  ```
- Result: **Passed: 224, Failed: 0, Skipped: 0, Total: 224, Exit code: 0**
- Build: `dotnet build MiniERP.sln -c Release -p:TreatWarningsAsErrors=true -p:NuGetAudit=false` -> **0 Warnings, 0 Errors**

## 2. Real SQL Server 2022 Integration Tests
- Command:
  ```bash
  MINIERP_TEST_SQLSERVER_DSN='Server=127.0.0.1,1433;Database=MiniERP_Healthcare;User Id=sa;Password=<DEV_PW>;TrustServerCertificate=True;Encrypt=True;' \
    dotnet test tests/MiniERP.Api.Tests/MiniERP.Api.Tests.csproj -c Release --no-build \
    --filter "Category=SqlServerIntegration" --nologo --verbosity normal
  ```
- Result: **Passed: 8, Failed: 0, Skipped: 0, Total: 8, Duration: 4.18s, Exit code: 0**
  - `Scenario00_HealthCheck_And_Auth_Succeed` — PASSED (PBKDF2 SHA-256 auth + `@@VERSION` probe)
  - `Scenario01_ConcurrentIssue_TwoRequests80From100_PreventNegativeStock` — PASSED (1 succeeded, 1 failed `ERR_INSUFFICIENT_STOCK`, balance == 20)
  - `Scenario02_DuplicateGoodsReceipt_IdempotencyPreventsDoubleStock` — PASSED (2nd call throws `ERR_DUPLICATE_REPLAY`, qty == 25)
  - `Scenario03_TransactionRollback_OnLedgerFailure_PreservesBalance` — PASSED (balance unchanged == 50, 0 orphan transactions)
  - `Scenario04_ExpiredLot_ExcludedFromFefo_PicksEarliestValidLot` — PASSED (expired untouched at 50, near emptied 15->0, far deducted 40->30)
  - `Scenario05_SelfApproval_BlockedAndAudited` — PASSED (`ERR_APPROVAL_SELF_DENIED` thrown; independent approver succeeded 40->38)
  - `Scenario06_SqlInjection_ParameterizedSearch_IsSafe` — PASSED (payload returned empty, `dbo.MedicalItems` intact)
  - `Scenario11_LotRecall_PreventsFurtherFefoIssuance` — PASSED (recalled lot blocked with `ERR_INSUFFICIENT_STOCK`)

## 3. SQL Server 2022 Real Backup & Restore (Scenario 12)
- `BACKUP DATABASE [MiniERP_Healthcare]` -> **914 pages in 0.308s (23.171 MB/sec)**
- `RESTORE VERIFYONLY ... WITH CHECKSUM` -> **The backup set on file 1 is valid.**
- `RESTORE DATABASE [MiniERP_Healthcare_RestoreVerify]` -> **914 pages in 0.113s (63.156 MB/sec)**
- Row counts matched identically: `MedicalItems`: 16 vs 16; `StockTransactions`: 5 vs 5.

## 4. Known Bug Caught & Fixed During Testing
- Running `sql/sqlserver/01_schema.sql` via `sqlcmd` initially failed on `StockAdjustments` (computed `PERSISTED` column) and `IX_StockTransactions_Idempotency` (filtered index) because `sqlcmd` defaults `QUOTED_IDENTIFIER OFF` (`Msg 1934`). Fixed by adding `SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON;` directly to `01_schema.sql` and `03_seed.sql`.
