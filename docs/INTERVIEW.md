# Interview notes: genealogy completeness

## Why this is distinct

This is not simply a larger genealogy tree. The trace endpoint is a bounded
graph walk for recall safety: deeper traversal must not turn an incomplete
result into a misleading complete answer.

## Walk through

`TraceabilityLogic.TraceWalkState` owns case-insensitive visited keys and the
completeness flag. `ErpDbService.GetTraceAsync` passes that state through both
backward and forward expansion. `TraceNodeDto.IsComplete` is serialized with
camel-case JSON naming and the dashboard warns when it is `false`.

## Proof and limits

The no-Oracle suite proves the state machine and dashboard contract. It does
not prove Oracle query behavior or a live HTTP trace. Full Oracle integration
and live HTTP smoke remain the next verification action.
