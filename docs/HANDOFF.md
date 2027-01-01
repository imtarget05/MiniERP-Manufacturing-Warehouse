# MiniERP handoff

## Checkpoint

- Repository: <https://github.com/imtarget05/MiniERP-Manufacturing-Warehouse>
- Base: `d0515f1bed05c222d7dc40fe65bfe1f34998c785`
- Branch: `feat/genealogy-completeness-signal`
- RED checkpoints:
  - `b85c09c80a823a5a6476ffbe843d3033b6448d44`
  - `5afa5cb0d5bfe673094fb08618989cb6ac9646d9`
- PR: [#2](https://github.com/imtarget05/MiniERP-Manufacturing-Warehouse/pull/2) (open; not merged)
- Existing open PR: #1 targets integration outbox; this branch does not modify that scope.

## Changed files

- `src/Services/TraceabilityLogic.cs`
- `src/Services/ErpDbService.Traceability.cs`
- `src/Models/ErpTraceabilityDtos.cs`
- `dashboard/app.js`
- focused tests in `TraceabilityPhase3Tests.cs` and
  `DashboardAssetContractTests.cs`

## Verification

- 229 no-Oracle tests passed.
- 17 focused trace/dashboard tests passed.
- Strict API build passed with 0 warnings and 0 errors.
- Dashboard JavaScript syntax check passed.
- `dotnet format src/MiniERP.Api.csproj --verify-no-changes --verbosity minimal`
  passed after applying the exact CI formatting diagnostics.
- QA Compose resolution now uses isolated local `minierp-qa_*` network and
  volume names instead of `portfolio-net` and the shared production volume.
- Isolated Oracle 23c Free container became healthy and
  `scripts/run-sql.sh` loaded 31 tables and 35 package subprograms.
- Full Oracle integration and live HTTP genealogy smoke remain NOT VERIFIED.
- PR #2 is open and was not merged.

No merge or deployment was performed. No live/customer Oracle database was
used; tests used an explicitly unreachable DSN.

## Next action

The local host has only .NET 10 while this test project is net8 and
RollForward=Major; integration tests reached an ASP.NET test-host
PipeWriter incompatibility under .NET 10. CI's setup-dotnet 8 path remains the
authoritative Oracle test runtime. Keep PR #1's outbox scope separate.
