# Design

## Context

See `proposal.md` — Why. `mix dala.deploy` currently runs `Doctor.preflight/2` (`run_preflight/3` in `lib/mix/tasks/dala.deploy.ex`), then hard-aborts when any diagnostic has `severity == :error` before build/device mutation. There is no CLI flag to override. `hot-deploy-workflow` requires preflight validation before mutation and actionable diagnostics; it does not define an explicit override.

## Goals / Non-Goals

**Goals:**
- Provide an explicit opt-in flag (name: `--skip-preflight`) to continue deploy when preflight returns errors.
- Preserve default safe behavior (no flag = abort on preflight errors).
- Keep preflight diagnostics visible in human and JSON output; mark that they were overridden.
- Cover dry-run output so operators can see the override state.

**Non-Goals:**
- Do not weaken or remove existing preflight checks.
- Do not auto-detect "safe to ignore" errors (e.g. 16KB only for emulator); the operator owns the override.
- Do not add override to unrelated commands in this change.
- Do not fix OTP cache provisioning / 16KB alignment / iOS sim include issues.

## Decisions

1. **Flag name `--skip-preflight` (boolean, default false).**
   - Rationale: matches user mental model; explicit and grep-friendly. Alternatives: `--force-preflight` (ambiguous), `--allow-preflight-errors` (verbose) — either acceptable, but `--skip-preflight` is clearest. The flag skips the *abort* gate, not the checks/reporting.

2. **Still run preflight and report diagnostics when overridden.**
   - Rationale: operators need to see what they are bypassing. The deploy report/JSON includes preflight diagnostics as today, plus `preflight_overridden: true` (or equivalent field) when the flag is set and errors were present.

3. **Gate only the abort, not check execution.**
   - Rationale: minimal behavior change; keeps diagnostics/preflight code path intact. Implementation: in `Mix.Tasks.Dala.Deploy`, compute `preflight_errors` as today; if errors exist and override is not set, abort as today; if override is set, emit a warning and continue.

4. **Dry-run reflects override.**
   - Rationale: dry-run already reports preflight; with override it should report "would continue despite preflight errors (overridden)" rather than "ok/error" ambiguity.

## Risks / Trade-offs

- [Risk] Operator bypasses a real blocker and gets a confusing build/runtime failure → Mitigation: loud warning "preflight errors overridden" + diagnostics still printed; default remains abort.
- [Risk] Flag name collides with future semantics → Mitigation: document as "skip preflight abort" in help text.
- [Risk] JSON consumers assume old shape → Mitigation: additive field only.

## Migration Plan

- Add flag to option parser/help text, gate in deploy task, add tests.
- Rollback: remove flag and restore unconditional abort.
