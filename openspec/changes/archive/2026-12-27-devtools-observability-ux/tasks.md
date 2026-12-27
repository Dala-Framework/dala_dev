# Tasks

## 1. Log streaming (log-streaming)

- [x] 1.1 Add/extend device-free tests for `DalaDev.LogCollector` target scoping and severity/pattern filtering (single target, all targets, empty result) and verify with `mix test test/dala_dev/log_collector_test.exs --exclude integration`.
- [x] 1.2 Implement log collector/CLI log-streaming target+filter behavior and structured JSONL export fields (timestamp, source target, severity, message) to satisfy the new tests; verify with `mix test test/dala_dev/log_collector_test.exs --exclude integration`.
- [x] 1.3 Add/extend server log streaming/buffer tests for labeled per-target entries and filter handling, then update `DalaDev.Server.LogStreamer`/LiveView UI to surface target/filter context; verify with `mix test test/dala_dev/server/log_streamer_test.exs test/dala_dev/server/log_buffer_test.exs --exclude integration`.

## 2. Crash dump analysis (crash-dump-analysis)

- [x] 2.1 Add device-free tests for remote crash-dump fetch success/failure reporting and partial-parse summaries (missing sections still return available info) and verify with `mix test test/dala_dev/crash_dump_test.exs --exclude integration`.
- [x] 2.2 Implement crash-dump fetch/summary/export behavior and actionable errors for unreachable target or invalid path; verify with `mix test test/dala_dev/crash_dump_test.exs --exclude integration`.
- [x] 2.3 Add/extend Mix task or web UI coverage for crash-dump report export/display (human-readable report includes summary + available sections) and verify with the targeted `mix test` file for that surface using `--exclude integration`.

## 3. Remote node debugging (remote-node-debugging)

- [x] 3.1 Add device-free tests for explicit target resolution/errors and structured inspection results (process/memory) in `DalaDev.Debugger`; verify with `mix test test/dala_dev/debugger_test.exs --exclude integration`.
- [x] 3.2 Implement bounded remote eval/trace timeout handling and target-labeled results/errors; verify with `mix test test/dala_dev/debugger_test.exs --exclude integration`.
- [x] 3.3 Update remote-debug CLI/TUI/web entry points to require/show explicit target context and surface bounded action status; verify with targeted tests (e.g. `test/mix/tasks/dala.debug_task_test.exs` and relevant TUI/server tests) using `--exclude integration`.

## 4. Hot deploy / hot update workflow (hot-deploy-workflow)

- [x] 4.1 Add device-free tests for resolved target visibility/selection and per-target hot-update reporting (module names/count, successes, failures); verify with `mix test test/dala_dev/hot_push_test.exs test/dala_dev/deployer_test.exs --exclude integration`.
- [x] 4.2 Implement hot-push/deploy result reporting and actionable recovery guidance for unreachable/disconnected targets; verify with `mix test test/dala_dev/hot_push_test.exs test/dala_dev/deployer_test.exs --exclude integration`.
- [x] 4.3 Update `mix dala.push`/`mix dala.deploy`/TUI task flows to show resolved targets before execution and per-target outcomes after; verify with targeted task/TUI tests using `--exclude integration`.

## 5. Design preview workbench (design-preview-workbench)

- [x] 5.1 Add LiveView tests for design canvas add/select/update/delete state transitions and generated output updates in `DalaDev.Server.DesignLive`; verify with `mix test test/dala_dev/server/design_live_test.exs --exclude integration`.
- [x] 5.2 Implement design preview state/output fixes needed for the tested flows, including empty-state output and selected-format output consistency; verify with `mix test test/dala_dev/server/design_live_test.exs --exclude integration`.
- [x] 5.3 Add export workflow (success and actionable failure preserving design state) with tests for the export handler/output; verify with `mix test test/dala_dev/server/design_live_test.exs --exclude integration`.

## 6. Cross-cutting verification

- [x] 6.1 Run `mix test --exclude integration` and confirm the full suite passes; fix any regressions caused by this change and re-run until green.
- [x] 6.2 Update relevant user-facing docs/guides for changed devtools workflows (logs/crash/debug/deploy/design UI) and verify referenced commands/options match implemented behavior.
