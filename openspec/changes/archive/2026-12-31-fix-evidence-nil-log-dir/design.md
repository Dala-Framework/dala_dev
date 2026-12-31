# Design

## Context

See `proposal.md` - Why. `DalaDev.Evidence.run/3` reads `:log_dir` with `Keyword.get(opts, :log_dir, default_log_dir())` (`lib/dala_dev/evidence.ex:49`). `DalaDev.NativeBuild` builds a context with `log_dir: Keyword.get(opts, :log_dir)` (default `nil`) and passes `log_dir: ctx.log_dir` to every `Evidence.run/3` call (`lib/dala_dev/native_build.ex:34,62,301,305,859,864,911,916`). Because the key is present with a `nil` value, `Keyword.get/3` returns `nil`, bypassing the default. `write_log/7` rescues its `File.mkdir_p!/1` failure and returns `nil`, but `prune_logs/2` then calls `Path.join(log_dir, "*.log")` and crashes.

## Goals / Non-Goals

**Goals:**
- Prevent the nil-log-dir crash and preserve evidence/log capture for existing callers that pass `log_dir: nil`.
- Keep the fix local to the Evidence API and covered by regression tests.

**Non-Goals:**
- Adding a "disable evidence logging" mode.
- Changing NativeBuild's option shape or other callers beyond what is needed for safety.
- Broader refactors of the evidence/diagnostics pipeline.

## Decisions

- **Normalize `nil` to the default log dir in `Evidence.run/3`.** Use `Keyword.get(opts, :log_dir) || default_log_dir()` (or equivalent nil-aware defaulting) so both absent and explicit-nil mean "use default". Alternative considered: only change NativeBuild to omit the key when nil; rejected because other current/future callers can hit the same footgun and the Evidence module already owns the default.
- **Make `prune_logs/2` defensive for nil.** Treat `nil` (or non-binary) log_dir as a no-op and return `:ok`. This is a secondary guard so pruning cannot crash the command path even if called directly. Alternative considered: raise a clear ArgumentError; rejected because pruning is best-effort housekeeping and crashing it would hide the real command result.
- **Leave `write_log/7` behavior as-is apart from receiving a valid dir.** It already rescues and returns `nil` on write failures; with run/3 normalized, the reported path is fixed without widening write_log's contract.

## Risks / Trade-offs

- [Explicit `log_dir: nil` previously behaved as "broken/log write fails silently"] → After the fix it will write logs to the default `.dala/logs` directory, which matches the documented default and is safer than crashing. No supported caller depends on the broken behavior.
- [Defensive `prune_logs/2` no-op could hide misuse] → Limited to nil/non-binary input; normal string paths keep existing behavior. The run/3 normalization is the primary fix.

## Open Questions

<!-- None. -->
