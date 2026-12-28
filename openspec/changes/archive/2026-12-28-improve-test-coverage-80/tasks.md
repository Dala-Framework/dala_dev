# Tasks

## 1. Baseline and testability seams

- [x] 1.1 Capture the ExCoveralls per-module baseline (`MIX_ENV=test mix coveralls`) and identify the lowest-coverage/high-impact modules needed to close the 49.0% -> 80% gap; verify the report runs locally and records overall/module coverage.
- [x] 1.2 Add or adjust minimal device-independent test seams (injectable command/runtime hooks or pure helpers) only where uncovered modules cannot be exercised safely; verify each new seam has unit coverage and `mix test` passes.

## 2. Mix task coverage

- [x] 2.1 Add unit tests for zero/near-zero coverage task modules (`Mix.Tasks.Dala.Devices`, `Dala.Server`, `Dala.Web`, `Dala_dev.Tui`, `Dala.Watch`, `Dala.Logs`, `Dala.Observer`, `Dala.Trace`) covering option parsing, primary paths, and error/output behavior via fixtures/captured IO/injected seams; verify the new task tests pass with `mix test`.
- [x] 2.2 Add unit tests for low-coverage task modules (`Dala.Provision`, `Dala.Publish`, `Dala.Publish.Android`, `Dala.Release`, `Dala.Release.Android`, `Dala.Install`, `Dala.Enable`, `Dala.Emulators`, `Dala.Icon`, `Dala.Screen`, `Dala.Connect`, `Dala.Push`, `Dala.PullFile`, `Dala.Sync`, `Dala.Deploy`, `Dala.Debug`, `Dala.Routes`) without real devices/toolchains; verify the new task tests pass with `mix test`.
- [x] 2.3 Expand tests for remaining partially covered task modules (`Dala.Cache`, `Dala.Clipboard`, `Dala.Location`, `Dala.FileLs`, `Dala.PushFile`, `Dala.Shell`, `Dala.Port`, `Dala.Gen.LiveScreen`, and similar) to cover missing success/failure branches; verify the updated task tests pass with `mix test`.

## 3. Server and LiveView coverage

- [x] 3.1 Add unit tests for uncovered server infrastructure modules (`DalaDev.Server.Endpoint`, layouts/router-support modules, buffers, streamers, workers, pollers) using existing test patterns and no external services; verify `mix test test/dala_dev/server` passes.
- [x] 3.2 Add LiveView/unit tests for uncovered dashboard/cluster/design/web/observer views and observer subviews covering mount, render, and key event/handle paths; verify the new LiveView tests pass with `mix test test/dala_dev/server`.

## 4. Core library coverage

- [x] 4.1 Add direct tests for uncovered deterministic core modules (`DalaDev.Application`, `DalaDev.Clipboard`, `DalaDev.Build.Config`, `DalaDev.Build.Ios.Script`, `DalaDev.Release.Script`, `DalaDev.Release.Signing`, `DalaDev.Release.Ios`, `DalaDev.Bench.ADBHelper`) covering representative success and edge/failure cases; verify the new tests pass with `mix test`.
- [x] 4.2 Add direct tests for uncovered deploy/discovery/file_transfer submodules (`DalaDev.Deploy.Android`, `DalaDev.Deploy.Ios`, `DalaDev.Discovery.IOS.*`, `DalaDev.FileTransfer.Physical`, `DalaDev.FileTransfer.Simulator`) using injectable seams/fixtures; verify the new tests pass with `mix test`.
- [ ] 4.3 Close remaining ExCoveralls gaps in other low-coverage deterministic modules (prioritizing documented public seams and high-risk helpers) and update AGENTS.md only if a new public API seam is introduced; verify targeted tests pass with `mix test` and the relevant module coverage increases in `mix coveralls`.

## 5. Coverage verification

- [ ] 5.1 Run the full default test suite and ExCoveralls report; verify `mix test` passes and `MIX_ENV=test mix coveralls` reports >= 80% overall line coverage for `lib/` without requiring real devices/emulators.
