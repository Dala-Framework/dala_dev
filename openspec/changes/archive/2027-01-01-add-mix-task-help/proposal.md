# Proposal

## Why

Mix tasks in `dala_dev` expose useful options and examples in `@moduledoc`, but there is no quick, consistent way to see a short guide without running the task or opening source. Adding a `-h`/`--help` flag gives users an immediate, non-destructive way to confirm usage for the task they are about to run.

## What Changes

- Add `-h` and `--help` support to all Mix tasks in this repository (`lib/mix/tasks/*.ex`, including `dala.*` and `dala_dev.*` tasks).
- When `-h` or `--help` is passed, the task prints a short guide for that specific task and exits without performing any other work (no deploy/build/connect/device side effects).
- The short guide includes the task's help summary and at least one usage example for that task (assumption: use the task's `@shortdoc` as the summary and include example/usage lines from the task's existing documentation; exact formatting is an implementation detail for the design).
- Centralize/help-standardize the behavior where practical so tasks remain consistent, including tasks that do not currently use `DalaDev.CLI.parse/2`.

## Capabilities

### New Capabilities
- `mix-task-help`: Consistent `-h`/`--help` short-guide behavior for Mix tasks in this repo, including help content and no-run exit semantics.

### Modified Capabilities
<!-- None. No existing spec-level requirement changes identified. -->

## Impact

- Affected code: `lib/mix/tasks/*.ex` (all Mix tasks in repo) and likely shared CLI/help helper code under `lib/dala_dev/` (e.g. `DalaDev.CLI` and/or a small dedicated helper).
- Affected behavior: CLI argument handling for every Mix task; tasks must detect help flags before executing normal task logic.
- Dependencies/systems: no new external dependencies expected; uses existing Mix task metadata (`@shortdoc`/`@moduledoc`) and current output conventions.
- Tests: add/adjust tests covering help-flag parsing/dispatch and representative task behavior (including a task that currently ignores args).
