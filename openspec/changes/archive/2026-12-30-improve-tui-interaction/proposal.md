# Proposal

## Why

`mix dala_dev.tui` renders device, task, output, and debug panes, but most interactions are placeholders: `Enter` on a task jumps to the Output tab without running it, `d` and `s` only write status text without deploying or streaming logs, and refresh/inspect perform blocking discovery and RPC calls inside event handlers. Output cannot scroll or grow while a stream runs, and focus/help/mouse/cancel behavior is incomplete. Developers cannot rely on the TUI as a real terminal dashboard, and slow operations can freeze the interface or leave stale selections on screen.

## What Changes

- Make TUI actions real and non-blocking: run tasks, deploy to the selected device, refresh devices/remote nodes, inspect a node, and stream/stop device logs through a managed background job runner with explicit in-flight, success, failure, and cancellation states.
- Add a task run flow in the Tasks tab: show the resolved invocation, prompt for required arguments and confirmation where appropriate, mark tasks that cannot safely run inside the TUI (long-lived/interactive servers) with an actionable shell-command hint, and capture stdout/stderr, exit status, and duration into the Output tab.
- Add an interactive output/log view: scrollable viewport with keyboard and mouse-wheel scrolling, bounded history/buffer, clear action, live append with tail-follow for log streams, and visible scroll/overflow state.
- Tighten navigation and input handling: keep nav/detail selection synchronized across tab switches and refreshes, skip task category headers in both directions, highlight the focused detail panel, make the help overlay modal, support `Esc` to close overlays/prompts/cancel jobs and stop streams, support `Ctrl+C` to quit, and support mouse click/wheel interaction and small-terminal layouts without crashing.
- Make startup and failures resilient: device discovery, missing external tools, RPC failures, and task failures surface as actionable status/empty states instead of crashing mount or blocking the event loop; ignore stale async results after newer requests.
- Add device-free seams and coverage for the new interactions, and update the TUI help text, footer hints, module docs, and `guides/tui.md`.

**Assumptions (best-judgment v1 scope):**

- "Improve support/interaction" means making the existing TUI dashboard genuinely usable end to end, not adding a new transport, web UI, or new device backend. Local default TUI is the target; the app remains transport-agnostic.
- Existing keybindings are preserved; new keys/actions are additive. `q` quits from the dashboard, `Ctrl+C` quits from anywhere, and modal prompts/help take precedence over normal navigation.
- Existing capabilities (`hot-deploy-workflow`, `log-streaming`, `remote-node-debugging`) remain authoritative for underlying workflow behavior; this change specifies how the TUI exposes and interacts with them.
- Core device actions use the selected device/node as the explicit target and never claim to have started an action unless it actually started.

## Capabilities

### New Capabilities

- `tui-interaction`: Interactive, non-blocking TUI behavior for executing tasks and device actions, handling argument/confirmation prompts, viewing/scrolling output and logs, navigating with keyboard/mouse, and surfacing actionable errors and cancellation.

### Modified Capabilities

- None. Existing capabilities keep their requirements; the TUI will satisfy them through the new interaction contract.

## Impact

- Affected code: `lib/dala_dev/tui.ex`, `lib/dala_dev/tui/**` (app lifecycle, state transitions, job/task execution, prompts, output/log model), `lib/dala_dev/tui/views/**`, `lib/dala_dev/tui/theme.ex`, `lib/mix/tasks/dala_dev.tui.ex`, and TUI tests under `test/dala_dev/tui*` and `test/mix/tasks/dala_dev.tui_task_test.exs`.
- Affected docs: TUI module docs, help overlay/footer, `guides/tui.md`, and the TUI section/public seams in `AGENTS.md` where new seams are added.
- APIs: existing `DalaDev.Tui.explore/1`, app startup, and existing keybindings remain compatible; additive state fields, action/runner seams, and keybindings are introduced for testability.
- Dependencies/systems: uses the existing `ex_ratatui` dependency (mouse capture, headless `test_mode`, `Runtime.inject_event/2`), existing `DalaDev` discovery/log/deploy APIs, and local task execution; no new external services. Default tests remain device-independent.
- Risks: long-running jobs and log streams must be cancelled cleanly and must not leak processes/ports; mouse capture and terminal state must always be restored on exit.
