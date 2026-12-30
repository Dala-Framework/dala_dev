# Design

## Context

See `proposal.md` for motivation and `specs/tui-interaction/spec.md` for the behavior contract.

The current TUI is a small ExRatatui callback app (`DalaDev.Tui.App`) with a pure-ish `DalaDev.Tui.State` and four pure view modules. It starts with `DalaDev.Tui.explore/1`, which calls `ExRatatui.App.start_link/1` and waits for the process to exit. `App.mount/1` currently calls device discovery and remote queries synchronously; `App.handle_event/2` also performs refresh and RPC inspection synchronously. There is no worker supervision, output model, prompt state, marking of selectable rows for mouse input, or task metadata beyond name/description/category.

ExRatatui provides the pieces this change needs without new dependencies: callback runtime with `handle_info/2`, `commands:` runtime options (including `Command.async/2`) under callbacks, `test_mode: {w, h}` with `Runtime.inject_event/2` and `Runtime.snapshot/1` for headless tests, and `mouse_capture: true` for local terminals. ExRatatui restores terminal modes (including mouse capture) on exit. Key and mouse event fields are lowercase strings; character keys use their string value, special keys include `"enter"`, `"esc"`, `"tab"`, `"backspace"`, `"page_up"`, `"page_down"`, `"home"`, `"end"`, and mouse events use `kind` values such as `"down"` and `"scroll_up"` with `button: "left"`.

DalaDev workflows have two output styles that the TUI must account for: Mix tasks write to stdout/stderr, while library entry points (`Deployer`, `LogCollector`, `Discovery`, `Remote`) either return data or call `DalaDev.Output`/print from arbitrary processes. Any direct terminal output while ExRatatui owns the TTY corrupts the screen.

## Goals / Non-Goals

**Goals:**

- Keep `render/2` and all transitions fast and pure enough to test without a terminal, devices, or running Mix tasks.
- Give every side effect a single owner and a safe cancellation/cleanup path.
- Keep existing public entry points (`DalaDev.Tui.explore/1`, `App.start_link/1` with `test_mode`/`name`, `State.handle_key/2`, `State.nav_items/1`, `State.detail_items/1`, `Tasks.*`, `Devices.*`, `Remote.*`, `Views.*.render/2`, `mix dala_dev.tui`) compatible while adding behavior.
- Make task/device/log behavior exercise existing DalaDev APIs rather than duplicating deploy or log logic.

**Non-Goals:**

- No new transport, web UI, or remote attachment mode; the TUI remains a local terminal app but its process layer stays transport-agnostic.
- No interactive shell emulation inside the TUI. Long-lived/interactive commands remain shell-command hints.
- No new device backend, log DB, or persistence layer; buffers and job history are in-memory for the TUI session.
- No redesign of `DalaDev.Output`, logging, or deployment semantics beyond what is needed to keep TUI output clean.

## Decisions

### 1. Stay on callback runtime and split pure transitions from effects

Keep `use ExRatatui.App` (callback runtime). Add a pure update layer in `DalaDev.Tui.State` (or a sibling `DalaDev.Tui.Update` called by it) that maps canonical input/internal events to `{:noreply, new_state}` or `{:noreply, new_state, [effect]}`. `DalaDev.Tui.App` converts `%ExRatatui.Event.*` structs to canonical inputs, runs the transition, executes returned effects through a runner seam, and returns `{:noreply, state_data}` (or `{:stop, state_data}` for quit). `State.handle_key/2` remains the compatibility seam: it delegates to the same pure transition for simple navigation/prompt keys and returns only the updated state, with existing tests updated only where behavior intentionally changes.

*Why:* the existing modules, tests, AGENTS.md seams, and docs are built around callbacks and `State.handle_key/2`. The reducer runtime would require rewriting every seam and still needs continuous stream messages, which Commands do not model well. `Command.async/2` is available under callbacks, but effects returned as tagged data make transitions testable without ExRatatui and let one runner own tasks, ports, streams, cancellation, and `handle_info` messages.

*Alternative considered:* migrate to `ExRatatui.App, runtime: :reducer` with Commands/Subscriptions. Rejected because it is a broad rewrite for little benefit and streaming logs still need a process sending messages.

### 2. A supervised job runner owns all work; the App process never blocks

Add a small runner boundary (behaviour plus default implementation) with operations like `start/2`, `cancel/1`, and `shutdown/1`. The default runner is a linked/owned process started from `mount/1` (with test injection via `App` start options), monitors each job process, and sends the App normalized messages tagged with a unique job id and request id:

- `{:tui_job, id, :started, meta}`
- `{:tui_job, id, :output, chunk}`
- `{:tui_job, id, :progress_or_meta, data}` (optional)
- `{:tui_job, id, :finished, result}`
- `{:tui_job, id, :failed, reason}`

Effects are data (`{:start_job, job_spec}`, `{:cancel_job, id}`, `{:shutdown}`) so the runner is swappable in tests. Jobs run in monitored processes (Task/DynamicSupervisor or equivalent) and never call back into the App except by sending these messages. `App.terminate/2` shuts down all jobs and ports; `App.handle_event` for quit does the same before returning `{:stop, ...}`.

Concurrency policy: at most one mutating foreground job (task or deploy) runs at a time; read-only refresh/inspect jobs can run concurrently but are deduplicated per target/domain; one log stream per target, with a new stream replacing or being rejected for the same target and the Output tab tracking the currently viewed stream. Requests carry monotonically increasing sequence ids and target keys; results are applied only if the id is still current and the target still exists.

*Why:* long-running tasks, log streams, Ports, and RPC calls must not live in the App GenServer, and cancellation must be deterministic. Explicit messages keep existing callback `handle_info/2` useful and make the runner easy to fake.

*Alternative considered:* spawning unlinked `Task.start` calls directly from `handle_event` or using only `Command.async/2`. Rejected: send-only tasks cannot be listed/cancelled reliably, stream workers need many messages, and ad-hoc tasks leak on quit or crash. (A tiny one-shot `Command.async` remains an option for simple fire-and-forget refresh, but a single runner keeps behavior uniform.)

### 3. Run Mix tasks as `mix` subprocesses with typed task metadata

Extend `DalaDev.Tui.Tasks` entries with declarative metadata: required/optional argument specs (flag name, placeholder, prompt, validation), confirmation requirement/severity, and execution mode (`:inline` or `:shell_hint`, with reason/hint text). Execute `:inline` tasks by spawning the project's `mix` executable via `Port` with an argv list (no shell interpolation), project cwd, inherited environment, and `stderr_to_stdout: true` for ordered combined output; the command preview is rendered separately with shell-escaped arguments. The runner streams output chunks, records start/end time, exit status, and cancellation, and always closes the Port. Tasks that start long-lived servers or interactive sessions (`server`, `web`, `debug`, `observer`, `watch`, `bench` if interactive, etc.) are `:shell_hint` and display the exact `mix dala.* ...` command to run in a normal shell. Task metadata is the single source of truth and tests assert every listed task has a mode and required fields.

Before starting, a pure flow resolves the command spec: Enter opens a prompt only when inputs are needed, then a confirmation step for mutating/destructive tasks shows the resolved command and explicit target; no input/confirmation starts immediately. Validation/confirmation failures never emit a start effect.

*Why:* running `Mix.Task.run/2` inside the live TUI process shares VM globals, `System.halt`, Mix shell state, compilation, and blocking I/O with the UI; a subprocess isolates crashes and captures stdout/stderr cleanly. It also matches what developers would run in a shell. `mix` absence or spawn failure becomes an actionable error.

*Alternative considered:* invoke task modules directly in-process and capture `DalaDev.Output`/group leader. Rejected for arbitrary Mix tasks because they may halt, block, mutate Mix state, or spawn servers; capture would need global/process-dictionary changes. Device deploy from the Devices tab uses the same subprocess path (`mix dala.deploy --device <id>`) so there is one execution and output boundary, while read-only refresh/inspect/logs use direct library calls in jobs.

### 4. Output and log data live in one bounded, sanitized buffer model

Add a pure output model (`OutputBuffer`-style) used by task output and log streams: append chunks split into lines, strip/collapse terminal control sequences (ANSI/OSC) and unsafe control chars, normalize tabs/CR, retain at most a configurable number of lines (default 5,000) and bytes, and track metadata (job id, kind, target, status, exit code, duration). Scrolling state is `(offset, follow?)` with clamping against the current visible line count; follow auto-tracks tail while true and disengages when the user scrolls up; appending while following pins to bottom; clearing empties lines only and preserves job/stream status. Rendering slices lines to the panel height and shows overflow/scroll/follow indicators. Log-stream chunks are batched/coalesced by the runner (short timer) so a noisy stream cannot flood the App mailbox; the App appends batches and can return `render?: false` when off-screen or use the runtime's normal render coalescing.

*Why:* a shared pure model gives identical behavior to tasks and logs, keeps memory bounded, makes scrolling tests deterministic, and protects the terminal from raw escape sequences in arbitrary output. Batching addresses ExRatatui's mailbox-pressure guidance.

### 5. Target-scoped device/log jobs wrap existing DalaDev modules

Refresh/inspect/log jobs call existing modules in worker processes: discovery via `Devices`/`DalaDev.Discovery.*` (never raising into the App), remote queries via `Remote`/RPC with bounded timeouts and per-node error capture, deploy via the task subprocess above. Log streaming wraps `DalaDev.LogCollector`: BEAM node targets and Android use the existing stream APIs; iOS sim/device targets use bounded polling through `collect_ios_sim_logs/2`/`collect_ios_device_logs/2` with line deduplication (or a streaming command if added in the collector), emitting normalized `{source, line}` entries. Any direct call that might print through `DalaDev.Output` runs under a process-scoped output capture/sink added to the output layer or is redirected to the job's output chunks; jobs must never write to standard output. Jobs resolve target identity from the selected device (serial/id/node) and include it in job metadata and output labels.

*Why:* reuses tested workflow code and keeps target identity explicit. Polling is an honest fallback where no stream API exists and still satisfies live append with clean stop.

### 6. Explicit input, modal, focus, and layout models

Introduce a canonical input mapping (`DalaDev.Tui.Input` or equivalent) from ExRatatui key/mouse/resize events to actions: navigation, tab switch, focus direction, enter, esc, help, quit (`q` outside modals and `Ctrl+C` anywhere), prompt text editing (printable chars including space, backspace, delete, ctrl+u, enter, esc), paging/home/end for output, mouse click with row/region hit-testing, and scroll wheel. Precedence is: quit from any non-prompt context, then active modal (prompt/confirm/help) consumes keys except its close/confirm/cancel, then normal tab actions. `Esc` cancels a prompt, closes help, stops/cancels the active stream/foreground job as appropriate, or leaves detail focus; the footer/help reflect the active context.

Modal state is explicit in `State` (`modal: nil | %{kind: :help | :prompt | :confirm, ...}`), replacing ad-hoc `show_help` while keeping the field or helper compatibility where tests use it. Prompts are rendered as centered popup widgets (`Clear` + block/paragraph/input or a simple pure text field model with cursor), and tests drive them with injected key events.

Device discovery in `mount/1` becomes non-blocking: mount creates the initial state from static `Tasks.list()` plus any injected seed data and schedules an immediate refresh job/message; discovery, remote queries, and errors arrive asynchronously. Selections are stored by stable key (`device.id/serial`, task `name`, node) and indices are recomputed/clamped after data changes so refresh/reorder never leaves stale details; focus/data dims control border style. All view geometry comes from a pure layout function taking `{width, height}` and returning named rects; render and mouse hit-testing share it, and dimensions update from `Resize` events (and initial/test frame size). Below a minimum usable size the layout returns a compact/notice render instead of computing negative widths/heights. Mouse capture is enabled for the default local start path (with an option to disable for tests/transports); scroll wheel routes to the focused panel or Output tab and updates the same scroll state as keyboard.

*Why:* one canonical input path removes stringly event handling and makes key vs mouse behavior equivalent; explicit modals avoid shortcuts leaking through overlays; stable-key selection fixes stale detail bugs; shared geometry makes mouse clicks testable and avoids duplicate layout math.

### 7. Failure hygiene and test seams

Every job wraps its work to convert exceptions/exits/timeouts into `:failed` messages with a human-readable reason; missing executables, no devices, no remotes, RPC failures, and malformed output are ordinary outcomes, not App crashes. `Devices.list/0` and `Remote.query/1` gain or use safe wrappers so one failing backend does not discard other results. Tests use pure state/update tests, buffer/layout/input unit tests, view render tests, and `ExRatatui` headless tests with `test_mode: {w, h}`, `name: nil`, `Runtime.inject_event/2`, fake runners/discovery/log sources, and process assertions for cleanup. Existing `:tui_starter` and `:tui_task_hooks` hooks remain; new injections are optional start options or app-env hooks so existing tests keep working.

## Risks / Trade-offs

- **Job/Port leaks on quit, cancel, or crash** → runner monitors every job, cancel sends shutdown and kills/closes Ports with a bounded wait then brutal kill, `App.terminate/2` tears down the runner, and tests assert no workers/Ports survive. A crashed runner is detected and reported without hanging the App.
- **Terminal corruption from raw output or escape sequences** → never let job processes inherit the TUI tty; Mix tasks run through a Port, library output is captured, and all output/log text is sanitized before display. Tests feed ANSI/OSC/control-char input through the buffer.
- **Noisy logs overwhelm the App mailbox or CPU** → runner batches chunks on a timer, buffer is bounded by lines and bytes, the Output view only slices what is visible, and log jobs can drop/coalesce old lines per policy. Tests assert bounded memory and no per-line message storm.
- **Mouse capture interferes with terminal text selection or unsupported terminals** → capture is opt-in configurable (default on for local interactive start, off in tests), the runtime restores it on exit including crashes, and all mouse actions have keyboard equivalents. If mouse input is unavailable, the TUI is fully usable from the keyboard.
- **Subprocess assumptions differ across environments (`mix`, PATH, MIX_ENV)** → resolve the executable explicitly, run in the project cwd, preserve the current Mix env, and report actionable errors when the executable cannot start. Non-TUI task behavior is unchanged because the same Mix task runs.
- **Task classification drifts as tasks are added** → metadata lives beside `Tasks.list/0`; tests enforce completeness and known shell-only tasks. Misclassification of a long-lived task as inline is mitigated by explicit confirmation/limits and by never reusing the App process for tasks.
- **Device/iOS logging differences** → adapters expose a uniform stream event shape; unsupported/failed streams show actionable status and can be retried; iOS polling may have latency/duplication, mitigated by dedup and bounded interval.
- **Large change surface in a small codebase** → implement in dependency order (pure models → runner → actions/prompts → output/logs → mouse/layout → resilience → docs), keeping old behavior working behind compatibility seams until tests cover replacements.

## Migration Plan

No persisted data or external API migration is required. Roll out additively: first pure input/output/state models and runner seam with tests, then switch App actions from synchronous placeholders to effects, then enable mouse/layout/resize improvements and startup resilience, updating docs and existing tests as behavior changes intentionally. Rollback is reverting the change's modules and docs; existing entry points and keybindings remain compatible so users do not need to change how they launch the TUI (`mix dala_dev.tui`), with optional start options for mouse/testing.
