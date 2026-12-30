# Tasks

## 1. Optional-dependency and compile-context warnings

- [x] 1.1 In `lib/dala_dev/server/log_streamer.ex`, `lib/dala_dev/server/watch_worker.ex`, `lib/dala_dev/server/device_poller.ex`, and `lib/dala_dev/server/elixir_logger.ex`, add module-scoped `@compile {:no_warn_undefined, Phoenix.PubSub}` (keeping existing PubSub calls/behavior unchanged) and verify `mix compile --warnings-as-errors` no longer reports undefined `Phoenix.PubSub` for these modules.
- [x] 1.2 In `lib/mix/tasks/dala.observer.ex`, make the default endpoint start call runtime-safe for the conditionally compiled `DalaDev.Server.Endpoint` (e.g. `apply/3` inside the default hook) without changing hook/ensure_started behavior, and verify the observer-task compile warning is gone.
- [x] 1.3 In `lib/mix/tasks/dala.connect.ex`, make the default `IEx.start/0` hook runtime-safe (preserving the `:iex_start` hook contract) and verify the IEx undefined/private compile warning is gone.

## 2. Dead/redundant clauses and type warnings

- [x] 2.1 Remove the unused `require Logger` from `lib/dala_dev/bench/device_observer.ex` and verify the unused-require warning is gone.
- [x] 2.2 In `lib/mix/tasks/dala.screen.ex`, collapse the unreachable capture result clauses into one binary-result branch that reports based on `--save-as` intent (saved path when save_as is set, byte count + hint when not) and verify the redundant-clause warning is gone; add/update a focused task test for both save_as and no-save_as outcomes if a test seam exists.
- [x] 2.3 In `lib/dala_dev/tui/state.ex`, remove the redundant `selected_remote != nil` comparison in `start_inspect/1` while preserving the existing node/loading guards, and verify the type warning is gone (run existing TUI state tests covering inspect/refresh paths).
- [x] 2.4 In `lib/dala_dev/tui/runner.ex`, remove the unreachable `Task.start/1` error branch (or match the only possible `{:ok, pid}` shape) and verify the unreachable-clause warning is gone.
- [x] 2.5 In `lib/dala_dev/benchmark.ex`, remove the unreachable `measure/3` catch-all clause and reorder `resolve_node/1` so `:all_nodes` maps to `Node.self()` before the generic atom clause; verify warnings are gone and add/update a focused test that `resolve_node(:all_nodes)` returns `Node.self()`.
- [x] 2.6 In `lib/dala_dev/bench/summary.ex`, remove/adjust unused empty-list clauses for `state_durations/1` and `screen_duration/2` only as supported by call sites, keeping empty-input behavior safe; verify warnings are gone and existing summary tests (if present) still pass.
- [x] 2.7 In `lib/dala_dev/debugger.ex` and `lib/dala_dev/remote.ex`, collapse redundant final atom clauses in PID resolver helpers into the existing atom branch without changing resolution behavior; verify redundant-clause warnings are gone and existing debugger/remote tests pass.
- [x] 2.8 In `lib/mix/tasks/dala.emulators.ex`, rewrite the `show_android/show_ios` selection logic in both `do_list/1` and `do_stop_all/1` to a clear `show_all = not android? and not ios?` form that preserves current semantics and verify both "always succeeds" type warnings are gone.

## 3. Battery bench option-shape warnings

- [x] 3.1 In `lib/mix/tasks/dala.battery_bench_android.ex` and `lib/mix/tasks/dala.battery_bench_ios.ex`, pass `poll_tick` options as a map matching `DalaDev.Bench.Session.tick/6` (`opts.start_time` dot access) while keeping the same keys/values, and verify the incompatible-types warnings for `poll_tick` are gone.
- [x] 3.2 In the same two tasks, replace the type-proven redundant `pkg || "(NOT SET)"` dry-run fallbacks with a safe explicit display value based on the actual `DalaDev.Config.bundle_id()` contract (keep user-facing output sensible when bundle id is missing) and verify the `||`-never-executed warnings are gone.

## 4. Verification

- [x] 4.1 Run `mix compile --warnings-as-errors` in `dala_dev` and confirm the reported warning set is eliminated.
- [x] 4.2 Run targeted tests for touched modules (at minimum `mix test test/dala_dev/benchmark_test.exs test/dala_dev/tui/state_test.exs test/dala_dev/tui/runner_test.exs test/dala_dev/debugger_test.exs` and any screen/summary/remote tests that exist) and confirm they pass; note any unrelated pre-existing failures separately.

## Workflow follow-up

- When the user is ready, ask to apply this change (implementation is a separate explicit step).
- After implementation/review, archive the change per the project's OpenSpec workflow.
