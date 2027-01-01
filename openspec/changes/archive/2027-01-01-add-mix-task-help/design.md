# Design

## Context

This repo defines 40+ Mix tasks under `lib/mix/tasks/` (`mix dala.*` and `mix dala_dev.tui`). Most tasks parse args through `DalaDev.CLI.parse/2`/`parse!/2` (which normalizes argv via `DalaDev.Utils.normalize_cli_args/1`), but a small set parse manually (`OptionParser.parse/1`, custom parsing) or ignore args. No task currently handles `-h`/`--help`. See `proposal.md` (Why/What Changes) and `specs/mix-task-help/spec.md` for the required behavior.

Constraints:
- All tasks in `lib/mix/tasks/` are in scope.
- `-h`/`--help` must show a short guide and exit without running normal task work.
- The guide must include help summary + at least one usage example for that task.
- Help must work even for strict option parsers and tasks that currently ignore args.

## Goals / Non-Goals

**Goals:**
- Provide one consistent help-flag behavior across every repo Mix task.
- Ensure help is detected before any task side effects (config loading, device discovery, builds, deploys, servers, file operations).
- Keep task-specific help short and grounded in existing task metadata/docs.

**Non-Goals:**
- Replacing `mix help <task>` or printing the full `@moduledoc`.
- Redesigning task option schemas or normal task output beyond the help path.
- Adding new CLI dependencies or a general-purpose CLI framework.

## Decisions

### 1. Add a shared help guard invoked before task logic
**Decision:** Introduce a small shared helper (e.g. `DalaDev.MixTaskHelp` or a `DalaDev.CLI` helper) with an API used by every task, such as `maybe_print_help(args, __MODULE__) :: boolean()`. Each task calls it at the top of `run/1` and returns immediately when it returns true.

**Rationale:** A top-of-`run/1` guard works for all task shapes, including tasks that ignore args, tasks that use strict `OptionParser.parse!/2`, and tasks that perform setup before parsing. It also makes "no normal work" enforceable by position.

**Alternatives considered:**
- *Handle only inside `DalaDev.CLI.parse/2`*: does not cover the 7 tasks that do not use CLI.parse, and would be too late for tasks that do work before parsing.
- *Add `help: :boolean` switch to every OptionParser call only*: misses no-parse tasks and requires every strict parser to accept the flag; still easy to forget when adding new tasks.
- *Use Mix's built-in help only*: does not satisfy the explicit `-h`/`--help` task-flag requirement.

### 2. Detect help from normalized raw argv
**Decision:** The helper detects `-h` or `--help` from normalized argv (using the existing CLI normalization path) before any option parsing. Help takes precedence over other args.

**Rationale:** Detection must not depend on task-specific switch definitions. Normalized raw-arg matching avoids strict-parse failures and preserves existing underscore/hyphen normalization behavior.

**Alternatives considered:**
- *Only detect after `OptionParser.parse`*: fails for strict parsers that reject unknown options and for tasks that never parse.

### 3. Render short guide from task metadata/docs
**Decision:** The helper renders a task-specific short guide using existing task metadata:
- summary line: task invocation name + `@shortdoc` (fallback to module task name when shortdoc is missing)
- examples: a small excerpt of usage/example command lines for that task, extracted from `@moduledoc` (prefer lines in Usage/Examples sections or lines containing the `mix <task.name>` invocation); if no explicit example lines are found, fall back to a minimal generated usage line (`mix <task.name>`).

**Rationale:** This satisfies "help + ex" without duplicating docs in every task. It keeps output short and task-specific while using information already maintained in task modules.

**Alternatives considered:**
- *Print full `@moduledoc`*: easy but not a short guide.
- *Hand-write a help string per task*: accurate but high drift/maintenance cost across 40+ tasks.
- *Print only shortdoc*: too little; misses the required example.

### 4. Use plain Output-friendly text and no side effects
**Decision:** Help output is plain text emitted through the project's normal output path (`DalaDev.Output.info/1` or equivalent) after minimal output configuration needed for visibility. The help path performs no app/config/device/network/build work.

**Rationale:** Keeps behavior consistent with existing CLI output conventions and the no-run requirement.

**Alternatives considered:**
- *Raw `IO.puts` in tasks*: would bypass output conventions.

### 5. Cover outliers explicitly
**Decision:** Tasks that do not currently use `DalaDev.CLI.parse/2` (`dala.doctor`, `dala.gen.live_screen`, `dala.provision`, `dala.release`, `dala.release.android`, `dala.watch_stop`, `dala_dev.tui`) receive the same top-of-run guard. Tasks that currently take no args still return help when `-h`/`--help` is passed.

**Rationale:** The user scope is all Mix tasks in this repo; outliers are where regressions are most likely.

**Alternatives considered:**
- *Only patch CLI.parse users*: violates scope.

## Risks / Trade-offs

- [Moduledoc example extraction misses a task's preferred example format] → Use a deterministic fallback (generated `mix <task.name>` usage line) so help always includes an example; add tests for representative moduledoc shapes.
- [A task performs side effects before the guard] → Place the guard as the first statement in `run/1`; add tests that assert no side-effect hook/command is invoked on help.
- [Strict parsers or manual parsers diverge] → Keep detection in shared raw-argv helper, not in OptionParser switches; cover both parse/parse!/manual/no-arg task styles in tests.
- [Help output becomes too verbose/inconsistent] → Define short format (summary + limited examples) in helper and keep it centralized.

## Migration Plan

- Add shared helper and tests first/alongside task wiring (implementation phase).
- Wire every task under `lib/mix/tasks/` to the guard.
- Run focused tests for helper + representative tasks, then project test suite as appropriate.
- Rollback is straightforward: revert the helper and task guard calls.

## Open Questions

- None blocking. Example selection/format details are constrained by the spec ("short guide", "help summary", "at least one usage example") and can be finalized during implementation without changing scope or task breakdown.
