# Design

## Context

See `proposal.md` — Why. The warnings are emitted by Elixir 1.18+ compilation/type checking when `dala_dev` is compiled as a dependency in a real app. The affected code spans server internals (optional Phoenix deps), Mix tasks, bench/TUI helpers, and remote debugger utilities. No OpenSpec behavior specs change (`.openspec.yaml` sets `skip_specs: true`).

Constraints:
- Keep runtime behavior unchanged for existing callers.
- Do not add dependencies.
- Keep optional Phoenix/IEx integration optional; CLI-only installs must still compile cleanly.
- Prefer local, explicit fixes over broad warning suppression.

## Goals / Non-Goals

**Goals:**
- Eliminate the reported compiler warnings with minimal, behavior-preserving edits.
- Fix the real shape/branch mismatches the warnings expose (screen capture result handling, bench `poll_tick` opts shape, shadowed `:all_nodes` clause).
- Keep optional-dep call sites readable and safe when the dep is absent at compile time.

**Non-Goals:**
- No refactor of bench/session architecture beyond the warning-shaped contract.
- No new runtime feature flags or API changes.
- No attempt to silence unrelated warnings not present in the reported log.

## Decisions

### 1) Optional Phoenix.PubSub modules: module-scoped `@compile {:no_warn_undefined, Phoenix.PubSub}`

Add `@compile {:no_warn_undefined, Phoenix.PubSub}` to `DalaDev.Server.LogStreamer`, `DalaDev.Server.WatchWorker`, `DalaDev.Server.DevicePoller`, and `DalaDev.Server.ElixirLogger`.

Rationale: these modules already live behind the Phoenix/dev-server surface and are exercised when PubSub is available; the warning is purely a missing-optional-dep compile-time signal. Module-scoped suppression keeps call sites unchanged and avoids runtime indirection.

Alternatives considered:
- `apply(Phoenix.PubSub, fun, args)`: removes warning but also removes compile-time checking when PubSub *is* present.
- `Code.ensure_loaded?(Phoenix.PubSub)` guards: would silently no-op when missing; that changes behavior and could hide broken server wiring.

### 2) Conditionally compiled Endpoint and IEx handoff: runtime-safe calls

For `Mix.Tasks.Dala.Observer`, invoke the endpoint through `apply(DalaDev.Server.Endpoint, :start_link, [])` in the default hook (or equivalent local no-warn boundary) because `DalaDev.Server.Endpoint` is only compiled when Phoenix.LiveView is available.

For `Mix.Tasks.Dala.Connect`, keep the `:iex_start` hook contract but make the default callable warning-safe for environments where `IEx` is not compiled in (use `apply(IEx, :start, [])` wrapped in the default zero-arity fun). Hook injection behavior remains the same.

Alternatives considered:
- `@compile {:no_warn_undefined, ...}` on the whole task modules: workable but broader than needed.
- Direct `IEx.start()` anonymous fun: still references `IEx.start/0` at compile time.

### 3) Screen capture: branch on requested intent, not result shape

`DalaDev.ScreenCapture.capture/2` returns `{:ok, path}` when `save_as` is passed (it writes the file) and `{:ok, png_binary}` when `save_as` is nil; both are binaries. Replace the two unreachable/ambiguous clauses in `Mix.Tasks.Dala.Screen.capture_screen/1` with one `{:ok, result} when is_binary(result)` branch that selects the message based on whether `save_as` was requested.

Rationale: preserves current capture API and fixes the dead-clause warning while also avoiding misreporting raw PNG bytes as a path.

Alternative considered:
- Change `ScreenCapture.capture/2` return shape (`{:ok, :saved, path}` / `{:ok, :bytes, bin}`): cleaner but a public API change with wider blast radius.

### 4) Type-checker dead/redundant clauses: delete or reorder only where semantics are proven

- `DalaDev.Bench.DeviceObserver`: remove unused `require Logger`.
- `DalaDev.Tui.State.start_inspect/1`: drop the redundant `state.selected_remote != nil` conjunct; the `nil` branch already established non-nil and `remote.node` is still checked.
- `DalaDev.Tui.Runner.start/2`: remove unreachable `{:error, reason}` branch (or pattern only on `{:ok, pid}`) since `Task.start/1` returns `{:ok, pid}`.
- `DalaDev.Benchmark.measure/3`: remove unreachable catch-all list clause; keep explicit error/result handling for the shapes actually produced.
- `DalaDev.Benchmark.resolve_node/1`: move `:all_nodes` handling before the generic atom clause (or special-case inside it) so the intended `Node.self()` mapping is reachable; this fixes a real shadowing bug surfaced by the warning.
- `DalaDev.Debugger.resolve_pid_safe/1` and `resolve_pid/1`, `DalaDev.Remote.Debugger.resolve_pid_local/1`: collapse the redundant final atom clause into the existing atom branch (the `{mod, fun}` guard already constrains that shape; remaining atoms are covered).
- `DalaDev.Bench.Summary.state_durations/1` and `screen_duration/2`: keep a single empty-list-safe implementation only if still needed by callers/types; otherwise remove unused empty clauses. Confirm with call sites before deletion.
- `Mix.Tasks.Dala.Emulators`: compute `show_all = not android? and not ios?`; then `show_android = android? or show_all`, `show_ios = ios? or show_all` for the same meaning with clearer boolean structure.

Rationale: each change follows the warning's evidence and preserves intended behavior.

### 5) Battery bench `poll_tick` options: pass a map matching `Session.tick/6`

`DalaDev.Bench.Session.tick/6` reads `opts.start_time` (dot access) and `opts[:node]`; callers currently pass keyword lists. Change Android/iOS bench task `poll_tick` call sites to pass a map (or change Session.tick to accept keyword) — prefer normalizing to a map at the call site to match existing `Session.tick` contract and type expectation.

Also remove `pkg || "(NOT SET)"` in dry-run output where `pkg` is already proven non-nil by the config call/type flow; use `pkg` directly (or a defensive explicit nil check only if `bundle_id/0` can actually return nil).

Rationale: resolves the type mismatch warning and aligns with Session.tick's current access pattern.

Alternative considered:
- Make `Session.tick` accept keyword lists and use `Keyword.fetch!`/`Access`: broader API tolerance but requires changing the session contract.

## Risks / Trade-offs

- [Screen capture message for nil save_as] → Mitigation: preserve the existing two user-visible messages ("saved to..." vs "captured N bytes / use --save-as") based on the option flag.
- [`:all_nodes` reorder changes behavior for a previously-shadowed case] → Mitigation: this matches the clause's explicit intent (`Node.self()`); add/adjust a focused unit test if one exists nearby.
- [Optional-dep warning suppression could hide a real missing-call issue in these modules] → Mitigation: keep suppression scoped to the exact module(s) and only for optional deps; server entry points already enforce ServerDeps.
- [Bench code is environment-specific and may lack direct tests] → Mitigation: keep change to argument shape only and run targeted compile/tests.

## Migration Plan

No deployment or migration. Land as a normal code change, run `mix compile --warnings-as-errors` and relevant tests.

## Open Questions

- None. The warning log provides the concrete failure set; remaining choices are local and do not affect spec-level behavior.
