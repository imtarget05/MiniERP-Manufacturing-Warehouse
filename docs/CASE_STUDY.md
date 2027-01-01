# MiniERP genealogy completeness

## Problem

`GET /api/trace/{lotCode}` intentionally caps genealogy traversal at four
transitions. Before this slice, callers could not distinguish a complete
four-level trace from a trace truncated at the safety limit.

## Change

The trace walk now tracks visited node keys and marks the root
`TraceNodeDto.IsComplete` as `false` when an unvisited production link exists
at the depth limit. The dashboard renders an accessible warning for partial
results. Cycles and duplicate links remain suppressed by the same visited set.

The implementation is database-free in its state logic and uses the existing
Oracle-backed traversal for integration. No OSS or new dependency was added.

## Evidence

Base: `d0515f1bed05c222d7dc40fe65bfe1f34998c785`

- No-Oracle baseline: 224 passed.
- Final no-Oracle suite:
  `ConnectionStrings__OracleDb='...127.0.0.1:1...' dotnet test tests/MiniERP.Api.Tests/MiniERP.Api.Tests.csproj -c Release --filter 'Category!=Integration' --no-restore`
  — 229 passed, 0 failed, 0 skipped.
- Focused trace and dashboard contract tests: 17 passed.
- Strict API build: 0 warnings, 0 errors.
- `node --check dashboard/app.js`: passed.
- Raw output: `docs/evidence/minierp-genealogy-completeness.txt`.

## Limits

The full Oracle integration suite and live HTTP genealogy smoke were not run.
The historical 302/302 Oracle evidence was not rerun. The local test DSN points
to an unreachable port and no customer or production database is used.
