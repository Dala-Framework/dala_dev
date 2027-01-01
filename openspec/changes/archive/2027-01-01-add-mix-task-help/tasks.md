# Tasks

## 1. Shared help guard and renderer

- [x] 1.1 Add a shared Mix-task help helper (e.g. `DalaDev.MixTaskHelp`) that detects `-h`/`--help` from normalized raw argv and returns/prints help for a given task module without side effects; verify with unit tests covering `-h`, `--help`, non-help args, and precedence when mixed with other args.
- [x] 1.2 Implement short-guide rendering in the helper using task metadata (`mix` task name + `@shortdoc`) and at least one usage example extracted from `@moduledoc`, with a deterministic fallback when examples are not found; verify with unit tests for representative task modules/moduledoc shapes and the fallback case.

## 2. Wire all Mix tasks

- [x] 2.1 Add the top-of-`run/1` help guard to every Mix task under `lib/mix/tasks/` that uses `DalaDev.CLI.parse/2` or `DalaDev.CLI.parse!/2`, ensuring help is checked before parsing/configuration/normal work; verify by running representative task tests (including a strict-parse task) that `-h`/`--help` prints help and exits without invoking normal task behavior.
- [x] 2.2 Add the same top-of-`run/1` help guard to Mix tasks that do not use `DalaDev.CLI.parse` (`dala.doctor`, `dala.gen.live_screen`, `dala.provision`, `dala.release`, `dala.release.android`, `dala.watch_stop`, `dala_dev.tui`), preserving their existing arg handling; verify with tests (or testable hook assertions) showing `-h`/`--help` prints help and does not execute their normal side effects.
- [x] 2.3 Add/update task-level regression coverage for the "all tasks in repo" scope (e.g. a test that enumerates `lib/mix/tasks/*.ex` task modules and asserts help-flag handling/guard presence or behavior) and document the `-h`/`--help` usage in the relevant user-facing docs where Mix task flags are described; verify the new test passes and the documented command/example matches actual task behavior.

## 3. Integration verification

- [x] 3.1 Run the focused tests for the help helper and touched Mix tasks, then run the project's relevant broader test suite (`mix test` or the closest targeted subset if environment constraints apply) to confirm no regressions; verify all executed tests pass.
