# Proposal

## Why

`mix compile --warnings-as-errors` (and normal compilation) surfaces a set of Elixir compiler warnings in `dala_dev` when it is compiled in a real host app. The warnings come from an unused require, unreachable/redundant clauses exposed by the Elixir 1.18+ gradual type checker, and undefined-module calls to optional dependencies (`Phoenix.PubSub`, `DalaDev.Server.Endpoint`, `IEx`) that are not present in every consumer environment. Left in place they break warning-clean builds and mask real regressions.

## What Changes

- Remove the unused `Logger` require in `DalaDev.Bench.DeviceObserver`.
- Collapse the redundant `DalaDev.Mix.Tasks.Screen.capture_screen/1` result clauses into one binary-result branch that reports based on whether `--save-as` was requested (the current second clause is unreachable because both success shapes are binaries).
- Make optional-dependency calls warning-safe in server modules that already assume the Phoenix stack is present only when loaded: `DalaDev.Server.LogStreamer`, `DalaDev.Server.WatchWorker`, `DalaDev.Server.DevicePoller`, and `DalaDev.Server.ElixirLogger` (Phoenix.PubSub). Keep runtime behavior identical when PubSub is available.
- Make the observer-task endpoint start call warning-safe for the conditionally-compiled `DalaDev.Server.Endpoint` module (`lib/mix/tasks/dala.observer.ex`).
- Make the `IEx.start/0` handoff in `Mix.Tasks.Dala.Connect` warning-safe without changing the IEx-start hook contract.
- Remove redundant/unreachable defensive clauses and dead branches flagged by the type checker: `DalaDev.Benchmark.measure/3` and `resolve_node/1`, `DalaDev.Bench.Summary.state_durations/1` and `screen_duration/2`, `DalaDev.Debugger.resolve_pid_safe/1` and `resolve_pid/1`, `DalaDev.Remote.Debugger.resolve_pid_local/1`, and the always-true `not android?` branches in `Mix.Tasks.Dala.Emulators`.
- Fix the type-mismatched `poll_tick` option passing in the Android/iOS battery bench tasks so the argument shape matches `DalaDev.Bench.Session.tick/6` (`opts.start_time` map access), and remove the now-redundant `pkg || "(NOT SET)"` fallbacks that the type checker proves unreachable.
- No public API or runtime behavior changes intended; this is a compile-warning cleanup.

## Capabilities

### New Capabilities

<!-- None. This change does not introduce a new spec-level capability. -->

### Modified Capabilities

<!-- None. No existing spec requirement changes; this is a warning-clean refactor.
     .openspec.yaml sets skip_specs: true so openspec validate accepts the zero-delta change. -->

## Impact

- Affected code: `lib/dala_dev/bench/device_observer.ex`, `lib/mix/tasks/dala.screen.ex`, `lib/dala_dev/server/log_streamer.ex`, `lib/dala_dev/server/watch_worker.ex`, `lib/dala_dev/server/device_poller.ex`, `lib/dala_dev/server/elixir_logger.ex`, `lib/mix/tasks/dala.connect.ex`, `lib/dala_dev/tui/state.ex`, `lib/mix/tasks/dala.observer.ex`, `lib/dala_dev/benchmark.ex`, `lib/mix/tasks/dala.emulators.ex`, `lib/dala_dev/tui/runner.ex`, `lib/mix/tasks/dala.battery_bench_android.ex`, `lib/mix/tasks/dala.battery_bench_ios.ex`, `lib/dala_dev/debugger.ex`, `lib/dala_dev/bench/summary.ex`, `lib/dala_dev/remote.ex`, and possibly `lib/dala_dev/bench/session.ex` (only if the option-shape contract needs clarifying).
- Dependencies: no new deps. Touches code paths around optional deps `phoenix_pubsub`/Phoenix LiveView and `IEx` availability.
- Risk: low, but the screen-capture branch and Session.tick option shape need behavior-preserving fixes (not blind deletion) because the warnings point at real shape mismatches.
