# Proposal

## Why

`dala_dev` has grown to roughly 33,000 lines across 132 modules. A handful of
mega-modules (1712-line `NativeBuild`, 1264-line `Deployer`, 1425/1305-line
battery benchmark tasks, 906-line `Provision`, 812-line `Doctor`, 609-line
`Remote`, 611-line `Discovery.IOS`) mix several responsibilities, and
cross-cutting concerns have been copy-pasted instead of shared. Examples found
during exploration:

- `format_bytes/1` is reimplemented in about 20 modules with slightly different
  output.
- `resolve_build_flags/1` and `describe_mode/1` are duplicated verbatim between
  the Android and iOS battery benchmark tasks.
- `adb` wrapper functions (`run_adb`, `adb`, `adb!`, `adb_out`, ...) and raw
  `System.cmd` calls are spread across 38 files.
- Mix task boilerplate (`normalize_cli_args` → `OptionParser.parse` →
  `Output.configure` → report) is repeated in every task.
- Embedded shell-script generators and platform logic live inside large task
  modules, making them hard to test or change.

The existing unit suite is broad (~120 test files) and gives us the safety net
for a structured, whole-codebase refactor. Doing it now lowers the cost of
every future feature and prevents the test seams documented in `AGENTS.md` from
drifting.

## What Changes

- **Shared CLI foundation**: add a small `DalaDev.CLI` helper that centralizes
  argv normalization, `OptionParser` setup, and `Output.configure/1` for Mix
  tasks, while preserving each task's switches, aliases, usage text, JSON
  output shapes, and public test seams.
- **Shared command runner**: add a `DalaDev.Cmd` abstraction for external
  process execution with timeout, `stderr_to_stdout`, and an injectable `:exec`
  test seam. Keep `DalaDev.Utils.run_adb_with_timeout/2` and
  `run_adb_for_device/3` as delegating public APIs. Replace ad-hoc `adb`
  wrappers and duplicate `System.cmd` call sites where the abstraction fits.
- **Shared formatting helpers**: consolidate byte-size formatting on one
  implementation (`DalaDev.Output.format_bytes/1` / `Utils.format_bytes/1` as
  appropriate) and replace the ~20 private copies, preserving existing call
  sites' expected output shapes where they are user-visible.
- **Decompose large modules behind stable facades**:
  - `DalaDev.NativeBuild` → focused build config/targets/Android/iOS modules
    with the existing module kept as the public facade/test seam.
  - `DalaDev.Deployer` → Android deployment, iOS deployment, beam collection,
    distribution push helpers, with `DalaDev.Deployer` as facade.
  - `DalaDev.Release` → script/template generation helpers separated from
    orchestration.
  - `DalaDev.Discovery.IOS`, `DalaDev.Remote`, `DalaDev.LogCollector`,
    `DalaDev.Debugger`, `DalaDev.IconGenerator`, `DalaDev.Emulators`,
    `DalaDev.EnvSnapshot` — split parsing/command-building from orchestration
    where it improves testability without changing public seams.
  - `Mix.Tasks.Dala.Provision` and `Mix.Tasks.Dala.Doctor` → library modules
    (`DalaDev.Provision`, `DalaDev.Doctor`) behind thin task wrappers; preserve
    exported test seams.
  - Battery benchmark tasks → extract shared bench flag resolution, dry-run
    description, polling/reporting, and platform-specific adapters into
    `DalaDev.Bench.*` modules; keep existing task helper functions public where
    tests depend on them.
  - Server LiveViews → extract duplicated formatting/refresh/log-filter helpers
    into shared modules; keep LiveView behaviour and routes unchanged.
- **Dead code and error-handling cleanup**: remove unreachable/unused code and
  consolidate inconsistent `{:ok, _}` / `{:error, _}` handling and raw output
  calls where a safe, local improvement is possible. Public behavior stays the
  same except minor output/error-message consistency cleanups.
- **Tests and quality gates**: keep the existing unit suite green, add targeted
  unit tests for every new extracted module/helper (pure parsing, command
  builders, formatters, flag resolution, CLI parsing), remove no public test
  seams, and reach clean `mix compile` (no new warnings) and
  `mix credo --strict` on touched code.

## Capabilities

### New Capabilities

None — this is a behavior-preserving internal refactor. No spec-level behavior
changes are intended; the change opts out of specs with `skip_specs: true` in
`.openspec.yaml`.

### Modified Capabilities

None.

## Impact

- **Code**: `lib/dala_dev/**` (most modules), `lib/mix/tasks/**` (all 34 CLI
  tasks touched for shared CLI boilerplate where applicable), `test/**` (new
  tests for extracted modules; existing tests kept passing).
- **Public APIs**: All Mix task names, flags (including underscored
  spellings), `--quiet`/`--json` modes, JSON output shapes, and the public test
  seams documented in `AGENTS.md` remain intact. `DalaDev.NativeBuild`,
  `DalaDev.Deployer`, etc. remain available as facades.
- **Dependencies**: No new dependencies. Phoenix/Bandit/PubSub and image/avatar
  deps remain optional as before.
- **Compatibility**: No breaking changes. Minor output/error-message wording
  may become more consistent where duplication previously diverged.
