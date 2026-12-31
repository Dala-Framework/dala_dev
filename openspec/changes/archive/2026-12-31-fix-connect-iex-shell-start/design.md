# Design

## Context

`Mix.Tasks.Dala.Connect` sets up device tunnels, connects Erlang distribution, then hands off to an interactive shell (see `proposal.md` — Why). The handoff currently calls `IEx.start/0` through the `:iex_start` hook default (`apply(IEx, :start, [])` after commit 50ff1ab). On Elixir 1.20.5, `IEx.start/0` is not a public/callable entrypoint, so the task crashes after successful connection. The reported failing path is `iex -S mix dala.connect`, where IEx is already running.

Constraints:
- Keep the existing `:iex_start` hook seam and `--no-iex` behavior.
- Support the documented `iex -S mix dala.connect` workflow.
- Avoid an undefined-function crash on Elixir 1.20.5.
- Planning only; no project code changes in this change.

## Goals / Non-Goals

**Goals:**
- Make shell handoff safe when invoked from an already-active IEx session.
- Provide a non-crashing, actionable fallback when no automatic IEx start path is available.
- Keep the fix small and covered by a focused task test.

**Non-Goals:**
- Redesigning device discovery/connection flow.
- Changing `--no-iex`, cookie/name options, or connection output.
- Guaranteeing a new interactive shell can be auto-started on every Elixir runtime where `IEx.start/0` is unavailable.

## Decisions

### 1. Skip handoff when IEx is already started
- **Decision:** Before attempting to start IEx, detect an active IEx session (`Code.ensure_loaded?(IEx)` and `IEx.started?()`) and return without starting another shell.
- **Rationale:** The reported case already has a live IEx session (`iex -S mix ...`). Starting a second shell is unnecessary and is the source of the crash.
- **Alternatives considered:**
  - Always call `IEx.start/0` via `apply`: keeps old behavior but crashes on Elixir 1.20.5. Rejected.
  - Remove IEx handoff entirely and always instruct users to run `iex -S mix`: fixes crash but regresses the plain `mix dala.connect` path on runtimes where auto-start works. Rejected.

### 2. Use a guarded fallback for non-IEx runtimes
- **Decision:** When no IEx session is active, attempt automatic start only through a guarded runtime path; if no callable start path is available or start fails with undefined-function/runtime incompatibility, emit a warning/hint to rerun with `iex -S mix dala.connect` and exit normally.
- **Rationale:** Preserves best-effort compatibility for environments where auto-start still works while eliminating the hard crash on Elixir 1.20.5.
- **Alternatives considered:**
  - Depend on `function_exported?(IEx, :start, 0)` only: returns false on some Elixir versions where private start is still callable, causing unnecessary fallback. Rejected.
  - Use private `IEx.Server.*` internals directly: not a stable public API. Rejected as primary path.

### 3. Preserve the hook seam for tests
- **Decision:** Keep `:iex_start` hook (`Map.get(hooks, :iex_start, ...)`) as the invocation seam; move default behavior into a small default function.
- **Rationale:** Existing test/override style in this codebase uses hook maps. A seam keeps the behavior testable without launching a real IEx.
- **Alternatives considered:**
  - Hardcode behavior with no hook: simpler but harder to test. Rejected.

## Risks / Trade-offs

- [Plain `mix dala.connect` on runtimes without a callable auto-start path may no longer drop into a shell automatically] → Emit explicit guidance to rerun with `iex -S mix dala.connect`; keep `iex -S` path working.
- [IEx API differences across Elixir versions] → Guard on `IEx.started?()` first and use defensive fallback for start path; add focused tests for started/not-started fallback behavior.
- [Behavior change in error mode] → Replace crash with actionable warning/hint; this is safer and user-facing.

## Migration Plan

- Land the task fix and tests in one change.
- Verify with targeted tests and a manual `iex -S mix dala.connect` smoke check on an Elixir 1.20+ runtime.
- Rollback is a single revert of the connect-task handoff change if regressions appear.

## Open Questions

<!-- None. The reported case and fallback behavior are determined by the runtime constraints above. -->
