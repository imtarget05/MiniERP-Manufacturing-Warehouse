# MiniERP — agent handoff

- Base verified for the genealogy completeness slice:
  `d0515f1bed05c222d7dc40fe65bfe1f34998c785`.
- Use a feature branch; do not merge `main`.
- Never run mutating tests against an unverified Oracle DSN. No-Oracle tests
  use `127.0.0.1:1/FREEPDB1`.
- Keep Oracle-backed integration and live HTTP smoke separate from the
  hermetic no-Oracle suite.
- Existing PR #1 is the integration-outbox scope. Do not duplicate or modify
  that scope in this branch.
- Record exact branch HEAD, commands, pass/fail counts, raw evidence and
  limitations in `docs/HANDOFF.md` and `docs/evidence/`.
