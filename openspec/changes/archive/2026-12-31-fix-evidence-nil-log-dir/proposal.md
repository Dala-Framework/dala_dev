# Proposal

## Why

`DalaDev.Evidence.run/3` crashes with `FunctionClauseError` (`IO.chardata_to_string/1` receiving `nil`) when its `log_dir` option is explicitly `nil`. `DalaDev.NativeBuild` passes `log_dir: ctx.log_dir` for every evidence-wrapped command, and `ctx.log_dir` defaults to `nil` when no log directory is configured, so native builds (for example `mix dala.deploy --native` / Gradle) fail before producing a structured build diagnostic.

## What Changes

- Make `Evidence.run/3` treat a `nil` `:log_dir` the same as an absent `:log_dir` by falling back to `Evidence.default_log_dir/0`.
- Make `Evidence.prune_logs/2` tolerate a `nil` log directory defensively (no-op) so pruning never crashes the evidence path.
- Add regression coverage for `Evidence.run/3` and `prune_logs/2` when `log_dir` is `nil`.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities

<!-- None. This is a bug fix restoring the intended evidence/log-capture behavior; no spec-level requirement changes. -->

## Impact

- Affected code: `lib/dala_dev/evidence.ex` (log-dir defaulting and pruning guard), `test/dala_dev/evidence_test.exs` (regression tests).
- Callers: `lib/dala_dev/native_build.ex` currently passes `log_dir: nil` by default; the fix makes the Evidence API robust to that existing call shape.
- No API or dependency changes; no breaking changes.
