# Proposal

## Why

`mix dala.deploy` (including `--native`) hard-aborts on any preflight error with no explicit override. In dala_dev 0.15.0 this blocks legitimate local verification when a cached OTP runtime fails a strict compatibility check (e.g. Android JNI libs reported as not 16 KB page-size compatible for an emulator target, or an iOS simulator OTP cache missing `aarch64-apple-iossimulator` includes) even when the operator understands the risk and wants to proceed or diagnose further. There is no `--skip-preflight`/`--force` escape hatch, so deploy cannot be used for recovery/diagnosis without repairing caches first.

## What Changes

- Add an explicit opt-in deploy flag to bypass preflight blocking (e.g. `--skip-preflight` / `--force-preflight`), defaulting to current safe behavior.
- When the override is used, deploy still runs and reports preflight diagnostics but does not abort solely because preflight returned errors; the override is recorded in human/JSON output.
- Keep default behavior unchanged: without the override, deploy validates prerequisites before mutation and aborts with actionable diagnostics.
- Document the risk: override is for local recovery/diagnosis; it does not make incompatible native runtimes compatible.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities
- `hot-deploy-workflow`: Allow an explicit operator override to continue deploy when preflight reports errors, while preserving default preflight-abort behavior and diagnostic reporting.

## Impact

- `lib/mix/tasks/dala.deploy.ex` (option parsing, preflight gating, dry-run/JSON output).
- `lib/dala_dev/doctor.ex` / preflight selection plumbing only if needed for override semantics (prefer keeping checks intact and only changing deploy gating/reporting).
- Tests for deploy task preflight behavior and JSON/human output.
- Docs/help text for `mix dala.deploy`.
