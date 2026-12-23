# BLOCKERS.md

| ID | Area | Blocker | Impact | Mitigation / Next Step |
|---|---|---|---|---|
| B-01 | Visual Studio GUI | Execution environment is Linux (Ubuntu 24.04) | Cannot visually launch Visual Studio 2022 GUI or SSMS GUI | Verified classic `MiniERP.sln` + `launchSettings.json` via `dotnet build` / `dotnet test`; validate F5 debugging on Windows |
| B-02 | Oracle Live Integration | No Oracle Free container running in this session | Oracle `Category=Integration` tests not executed live | All 224 Oracle unit & contract tests passed; Oracle source & CI untouched |
| B-03 | Scope / Session Budget | Full 120-question bank, 20 coding exercises, and dashboard UI expansion | Not completed in this single pass | Core P0 architecture, SQL Server 2022 schema, API, real integration tests, backup/restore, and Health Tracker `.NET` module are done; continue in follow-up task |
