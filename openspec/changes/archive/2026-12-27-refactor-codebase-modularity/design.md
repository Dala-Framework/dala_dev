# Design

## Context

`dala_dev` is an Elixir 1.18+ Mix-toolkit project (see `proposal.md` for why we
are refactoring). Constraints that shape the design:

- `AGENTS.md` documents a large set of **public API seams** (functions used
  directly by unit tests, plus Mix tasks with documented flags/JSON output).
  Existing tests call module-qualified functions such as
  `Mix.Tasks.Dala.BatteryBenchAndroid.resolve_build_flags/1`,
  `Mix.Tasks.Dala.Provision.diagnose_xcodebuild_failure/1`,
  `DalaDev.NativeBuild.narrow_platforms_for_device/2`,
  `DalaDev.Utils.run_adb_with_timeout/2`, etc. Names and arities must stay
  stable.
- Credo runs strict with `Credo.Check.Readability.Specs`; every public function
  needs `@doc`/`@doc false` and `@spec` to pass `mix credo --strict`.
- Compile-time `~r//` literals are unsafe on newer OTP; use
  `DalaDev.Utils.compile_regex/2` or runtime `Regex.compile!/2`.
- Optional-dependency boundary: `phoenix_live_view`, `bandit`, `phoenix_pubsub`,
  `plug_crypto`, `image`, and `avatarz` are optional. Only
  `lib/dala_dev/server/**` may reference Phoenix modules at compile time, and
  server code remains behind `DalaDev.ServerDeps.ensure_available!/0`.
- Output convention: user-facing CLI output goes through `DalaDev.Output`
  (`--quiet`/`--json` aware). Direct `IO.puts` is reserved for file/data
  writing (CSV/JSON logs) and interactive shell loops.
- No new dependencies are desired; the existing test suite (~148 test modules)
  is the safety net.

## Goals / Non-Goals

**Goals:**

- Provide single-source-of-truth foundations for CLI parsing, external command
  execution, and byte-size formatting, then migrate duplicated call sites.
- Break the largest/most tangled modules into cohesive units behind thin
  facade modules that preserve every documented public seam.
- Remove duplicated helpers and dead code, and make error-handling/output
  consistent where it is safe to do so.
- Add focused unit tests for all new extracted modules/helpers.
- Finish with a clean compile (no new warnings), `mix credo --strict`, and the
  full unit suite green.

**Non-Goals:**

- No new user-facing features, CLI flags, task names, JSON schemas, or
  dependency changes.
- No rewrite of the plugin/device/server architecture; decomposition only.
- Do not force command/streaming paths through a generic runner when they rely
  on live streaming or custom long-running semantics (`xcodebuild` verbose
  streaming, `logcat`/`log stream` ports, interactive shell loops).
- Do not change behavior that existing tests pin down; where output/error
  wording differs between duplicate implementations, prefer the canonical
  format and adjust tests only when the cleanup is intentional and local.

## Decisions

### D1. Shared Mix task CLI helper — `DalaDev.CLI`

Every option-parsing Mix task currently repeats:

```elixir
args = DalaDev.Utils.normalize_cli_args(args || [])
{opts, _, _} = OptionParser.parse(args, switches: @switches)
DalaDev.Output.configure(quiet: opts[:quiet], json: opts[:json])
```

Introduce `DalaDev.CLI` with two small functions:

- `parse(args, opts)` — accepts `switches:` (required) and optional
  `aliases:`, normalizes argv through `Utils.normalize_cli_args/1`, and calls
  `OptionParser.parse/2`, returning the same `{opts, positional, invalid}`
  tuple as `OptionParser` so tasks that inspect positional/invalid args keep
  working.
- `configure_output(opts)` — delegates to
  `DalaDev.Output.configure(quiet: opts[:quiet], json: opts[:json])`.

Rationale: explicit helper calls fit the existing task style and preserve
per-task switch lists, help text, and output behavior. Alternative considered:
a `use Mix.Tasks.Dala.Base` macro; rejected because it hides switches and
produces a large mechanical diff with less clarity for task authors. Migrate
tasks that already use the pattern; leave tasks that do not parse options
unchanged.

### D2. Shared command runner — `DalaDev.Cmd`

Add `DalaDev.Cmd` as the single external-process abstraction:

- `exec(cmd, args, opts \\ []) :: {:ok, {output, exit_code}} | {:error, term()}`
  — raw execution, no trimming. Options: `timeout:` (default `:infinity`),
  `stderr_to_stdout:` (default `true`), `cd:`, `env:`, and an injectable
  `exec:` test seam with signature `(cmd, args, opts) -> {output, exit_code}`.
  Timeouts reuse the `Task.async` + `Task.yield`/`Task.shutdown` approach
  already used by `Utils.run_adb_with_timeout/2`, returning
  `{:error, :timeout}`.
- `run(cmd, args, opts \\ []) :: {:ok, String.t()} | {:error, term()}` —
  convenience wrapper over `exec/3`: trims output, returns `{:ok, trimmed}` on
  exit 0 and `{:error, trimmed}` on non-zero exit (preserving `:timeout` and
  crash error terms).
- Keep ADB-specific public seams in `DalaDev.Utils`: `run_adb_with_timeout/2`
  (including its documented 2-arity `:exec` override shape and default 8000ms
  timeout) and `run_adb_for_device/3` delegate to `Cmd` so existing callers and
  tests keep working unchanged.

Migration targets (replace private wrappers and simple `System.cmd` calls
whose return semantics map 1:1):

- private adb helpers in `Deployer`, `Discovery.Android`, `Tunnel`,
  `FileTransfer.Android`, `Bench.ADBHelper` (`run/2`, `run_raw/2`), and the
  battery-bench Android task (`adb/2`, `adb!/2`, `adb_out/2`);
- simple non-ADB `System.cmd` sites in discovery/bench/preflight/probe etc.
  where no streaming or custom output handling is required. Keep streaming
  paths and wrappers that add custom semantics (e.g. `adb!` warning-and-empty
  behavior) as thin local functions built on `Cmd`.

Alternative considered: add generic execution to `DalaDev.Utils` only. Rejected
because `Utils` is already a grab-bag and non-ADB commands need the same
timeout/test-seam behavior; a dedicated module keeps contracts clear.

### D3. Canonical byte formatting

`DalaDev.Output.format_bytes/1` and `DalaDev.Utils.format_bytes/1` already
produce the same "512 B" / "1.5 KB" / "2.0 MB" / "2.0 GB" output, but private
copies exist in ~20 modules (server LiveViews, `Tui.State`, `Debugger`,
`ClusterViz`, observer panels, tasks). Decide:

- `DalaDev.Utils.format_bytes/1` is the canonical full-style formatter;
  `DalaDev.Output.format_bytes/1` delegates to it (both public functions stay).
- Replace identical private copies with `Utils.format_bytes/1`; callers that
  accept `nil` keep a tiny local clause (`nil -> "0 B"` / `"N/A"`) where that
  behavior is tested.
- Keep intentionally different formats as documented module-specific public
  seams: `Mix.Tasks.Dala.Cache.format_size/1` ("2.50 GB" two-decimal GB),
  `Mix.Tasks.Dala.Release.Android.format_size/1` ("1.0K"/"1.0M"), and any
  other variant pinned by tests. They may share a low-level helper if it stays
  simple, but must not change their asserted output.

### D4. Facade decomposition of large modules

General rule: move implementation to focused modules in a namespace, leave the
original module as a thin facade that keeps its existing public functions
(including `@doc false` test seams) delegating to the new module. New modules
must not call back into the facade (no cycles). `mix credo` must stay clean.

Planned decompositions:

| Existing module | Extracted modules (facade remains) | Responsibilities moved |
| --- | --- | --- |
| `DalaDev.NativeBuild` (1712) | `DalaDev.Build.Config`, `DalaDev.Build.Targets`, `DalaDev.Build.Android`, `DalaDev.Build.Ios`, `DalaDev.Build.Ios.Script` | config loading/elixir-lib resolution; platform narrowing, iOS target selection, toolchain/SDK detection, device ID parsing; Gradle/APK/OTP push + release signing; simulator/device iOS build + signing identity/profile resolution; `build_device.sh` script template rendering (preserve exact generated script content) |
| `DalaDev.Deployer` (1264) | `DalaDev.Deploy.Android`, `DalaDev.Deploy.Ios`, `DalaDev.Deploy.Beams`, `DalaDev.Deploy.Dist` | erts/stdlib/exqlite/app-priv/beam push + restart; simulator/physical iOS deploy + IP/UDID resolution; beam dir collection/counting/crypto shim; local dist + dist push |
| `DalaDev.Release` (681) | `DalaDev.Release.Signing`, `DalaDev.Release.Script`, `DalaDev.Release.Ios` | distribution signing identity/profile + mobileprovision parsing; release env/device script generation; `build_ipa` orchestration |
| `DalaDev.Discovery.IOS` (611) | `DalaDev.Discovery.IOS.Parsing`, `DalaDev.Discovery.IOS.Devices`, `DalaDev.Discovery.IOS.Control` | simctl/devicectl output parsing; simulator/physical listing, LAN/EPMD discovery, IP resolution; simctl/devicectl launch/terminate/restart/accessibility commands |
| `DalaDev.Remote` (609) | `DalaDev.Remote.Format` (and/or data-gathering submodules as needed) | pure formatting/inspection helpers separated from the GenServer/API; keep GenServer + public API stable |
| `Mix.Tasks.Dala.Provision` (906) | `DalaDev.Provision` (+ focused helper submodules if still large) | signing/team/profile resolution, xcodeproj/pbxproj + Swift stub generation, xcodebuild invocation, `diagnose_xcodebuild_failure/1` (task keeps public delegating function) |
| `Mix.Tasks.Dala.Doctor` (812) | `DalaDev.Doctor` (and check-group submodules: tools/project/devices) | environment/project/device checks returning structured check results; task formats/prints them |
| Battery bench tasks (1425 + 1305) | `DalaDev.Bench.Flags`, `DalaDev.Bench.DryRun`, `DalaDev.Bench.Session` (shared loop helpers) | shared `resolve_build_flags/1`, `describe_mode/1`, header generation, dry-run description; shared polling/session helpers where identical, keeping platform-specific adapters in task or `Bench.Ios`/`Bench.Android`; task public helper functions delegate |
| Server LiveViews | shared helpers via `Utils.format_bytes` + `DalaDev.Server.Live.Helpers` if duplication warrants | dedupe `format_bytes`, repeated mount/refresh/log-filter boilerplate; preserve routes, events, assign names, templates |

Each extraction's acceptance criteria: existing tests pass without changing
assertions (except intentional canonical output updates), new unit tests cover
the moved pure functions/command builders, facade exports still documented,
and no behavior change in task CLI output/flags.

### D5. Output/error cleanup

- Replace raw `Mix.shell().info` / `IO.puts` user-facing calls outside Output,
  file writers, and interactive shells with `DalaDev.Output.*` only where
  output mode (`--quiet`/`--json`) is meant to apply and existing tests still
  pass.
- Normalize small formatting/error-message inconsistencies discovered while
  deduplicating (e.g. error tuple handling via `DalaDev.Error.format/1` where
  it already fits); keep return shapes unchanged (`{:ok, _}`/`{:error, _}`).
- Surface dead code found by compilation warnings/credo/static analysis and
  remove only after confirming no test/docs reference.

## Risks / Trade-offs

- [Large blast radius across 132 modules] → Phased delivery with one commit per
  phase/area; run targeted test files after each extraction and the full suite
  per phase; keep facades strictly delegating so rollback is localized.
- [Breaking hidden public seams] → Inventory all functions referenced by tests
  (`grep` over `test/`) and `AGENTS.md` before moving code; keep names/arities
  on the facade; add delegation tests where useful.
- [`Cmd` unification changes exit-code/trim semantics] → Preserve exact
  return contracts per existing wrapper; expose raw `exec/3` vs trimmed
  `run/3`; leave streaming/long-running commands alone unless clearly safe.
- [Script template extraction alters generated build scripts] → Extract script
  strings verbatim into a template module; add regression tests comparing
  generated output for representative inputs.
- [Formatting consolidation changes user-visible strings] → Only collapse
  identical-format copies; keep specialized public formatters and their tests
  as-is.
- [Credo strict fails on new modules] → Add `@doc`/`@doc false` + `@spec` for
  every new public function and run `mix credo --strict` per phase.
- [Optional dependency compile order] → Do not introduce Phoenix references
  outside `lib/dala_dev/server/`; keep `ServerDeps` guard at task entry.

## Migration Plan

1. **Baseline**: `mix deps.get`, run `mix test`, compile, and `mix credo
   --strict`; record pre-existing failures/warnings so they are not attributed
   to the refactor.
2. **Foundations**: add `DalaDev.CLI`, `DalaDev.Cmd`, canonical formatting
   delegation + tests; make `Utils` ADB helpers delegate; migrate tasks and
   duplicate wrappers incrementally.
3. **Build/deploy core**: decompose `NativeBuild` and `Deployer` behind facades;
   run their dedicated test files.
4. **Task/library extractions**: Provision, Doctor, Release, battery bench
   shared modules, Discovery.IOS, Remote, and other audit targets (Debugger,
   LogCollector, IconGenerator, Emulators, EnvSnapshot, server/TUI helpers).
5. **Final sweep**: remove dead code, output/error cleanup, docs update
   (`AGENTS.md` public seams/module list, module docs), formatting.
6. **Verification gates**: full unit suite green, `mix compile --force` with no
   new warnings, `mix credo --strict`, `mix format --check-formatted`.

No runtime migration or feature flags are needed; each phase is independently
revertible via its commit.
