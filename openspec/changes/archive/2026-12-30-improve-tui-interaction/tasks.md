# Tasks

## 1. Input, modal, and selection state

- [x] 1.1 Add a pure input mapper for TUI events (normalize ExRatatui key/mouse/resize events into canonical actions, including character/space keys, edit keys, navigation keys, paging, `ctrl+c`, `q`, and mouse click/scroll) and verify with unit tests covering each mapping and unknown events.
- [x] 1.2 Extend TUI state with explicit modal state for help, argument prompts, and confirmations, enforce modal key precedence (close/cancel/confirm only), and preserve `State.handle_key/2` compatibility; verify with state tests for key precedence, prompt editing/cancel, confirmation, and help open/close.
- [x] 1.3 Make tab switches, focus changes, and selection updates keep stable item keys and clamp indices after data changes, with category headers skipped in both directions; verify with state tests for reorder, removal, empty lists, boundary navigation, and detail synchronization.
- [x] 1.4 Document new/changed TUI state and input public seams in `AGENTS.md` and update `DalaDev.Tui.State` module docs; verify the documented functions match exported arities (`mix compile --warnings-as-errors`).

## 2. Output buffer and layout geometry

- [x] 2.1 Implement a pure bounded output buffer (append chunks/lines, sanitize ANSI/OSC/control characters, enforce line and byte limits, scroll/follow state, clear without dropping metadata, viewport slicing, overflow indicators) and verify with unit tests for sanitization, bounds, follow disengage/resume, scrolling limits, and clearing.
- [x] 2.2 Implement a pure layout function returning named rects for header, body, nav, detail, status, footer, and overlays, plus mouse hit-testing that maps coordinates to tabs, selectable rows, panels, or output scrolling using those rects; verify with tests for normal, small, and zero-size terminals and scrolled row mapping.
- [x] 2.3 Document the output buffer and layout public seams in `AGENTS.md` and module docs; verify with `mix compile --warnings-as-errors`.

## 3. Job runner and effect execution

- [x] 3.1 Define the runner boundary and job metadata (job id, kind, target, status, output, result/error) and implement the default runner with monitored worker processes, normalized job messages, cancellation, and shutdown cleanup; verify with unit tests for start/output/finish/fail (including raised and exited jobs), cancel, shutdown, and no surviving worker processes.
- [x] 3.2 Wire the runner into `DalaDev.Tui.App` through start-option injection, translate terminal events through pure state transitions that return effects, execute effects through the runner, and handle job messages in `handle_info/2`; verify with headless ExRatatui tests (`test_mode`, `Runtime.inject_event/2`) that a slow job does not block key handling/rendering and that quit shuts the runner down cleanly.
- [x] 3.3 Add request generation/deduplication and concurrency rules (one mutating foreground job; read-only jobs deduplicated per target; log streams tracked per target; stale results ignored), and verify with state/integration tests for superseded responses, duplicate starts, and conflicting foreground actions.

## 4. Task metadata and task execution flow

- [x] 4.1 Extend `DalaDev.Tui.Tasks` entries with declarative metadata (argument prompts/validation, mutating/confirmation classification, `:inline` vs `:shell_hint` execution mode with reason/hint) and classify all listed tasks; verify with task tests asserting every listed task has complete metadata and shell-only tasks are marked with actionable hints.
- [x] 4.2 Implement the pure task-run flow: Enter resolves argument prompts, validates required input, previews the shell-escaped command, requires confirmation for mutating/destructive tasks, and refuses shell-hint tasks with their command; verify with state tests for no-input run, missing/edited/cancelled arguments, confirmation accept/cancel, and shell-hint refusal (no start effect emitted on cancel/invalid).
- [x] 4.3 Implement the subprocess task executor using an argv-based `mix` Port in the project directory with combined stdout/stderr streaming, duration/exit status capture, spawn-error reporting, and cancellation/kill cleanup; verify with device-independent fixture tests for streaming output, non-zero exit, missing executable, and cancelled process cleanup.
- [x] 4.4 Connect task effects and results to the Output state/status, including success/failure metadata and actionable errors, and verify with headless integration tests using a fake runner/executor; update task-flow help/footer text, `guides/tui.md`, TUI module docs, and new seams in `AGENTS.md`.

## 5. Device actions and log streaming

- [x] 5.1 Convert refresh and remote-node inspection into non-blocking jobs with safe discovery/query wrappers, per-node timeout/error capture, and partial-result handling; verify with injected discovery/remote fakes covering success, partial failure, timeout, and raised exceptions without crashing the app.
- [x] 5.2 Wire the Devices-tab deploy action to a confirmed target-scoped deploy command (`mix dala.deploy --device <id>`) through the task runner, showing explicit target context and recovery guidance on failure; verify with state/integration tests for selection, confirmation/cancel, missing device, success, and failure outcomes.
- [x] 5.3 Implement target-scoped log-source adapters emitting normalized stream events for supported platforms (existing BEAM/Android stream APIs and an iOS polling fallback with duplicate suppression), with clean stop/error/end handling; verify with fake log sources and unit tests for emitted entries, target labels, stop cleanup, failure, and retry.
- [x] 5.4 Wire log start/stop, output labeling, stream status, and stop/retry actions into App and views, and verify stream output enters the bounded buffer and stops without leaked workers; update device/log help and footer text, `guides/tui.md`, TUI docs, and new seams in `AGENTS.md`.

## 6. App lifecycle, startup resilience, mouse, and resize

- [x] 6.1 Make `App.mount/1` non-blocking by starting with static/seed data and scheduling the initial refresh asynchronously; verify with tests using slow/failing discovery and remote fakes that mount returns promptly, the TUI stays interactive, and actionable status/empty states appear.
- [x] 6.2 Handle resize events by updating stored dimensions and using the layout's compact fallback below usable sizes; verify with tests injecting resize events to small dimensions and asserting render output has no negative rects or crashes.
- [x] 6.3 Enable mouse capture for the local `DalaDev.Tui.explore/1` start path (configurable off for tests/transports) and route mouse clicks/scroll events through hit-testing to tabs, rows, focus, and output scrolling; verify with headless tests injecting mouse events and asserting state/output equivalence to keyboard actions, plus a test that the start option is passed.
- [x] 6.4 Enforce quit/cancel cleanup across `q`, `ctrl+c`, `Esc`, modal precedence, and `terminate/2`, and verify with integration tests that active jobs/streams are cancelled, terminal/mouse options are left to ExRatatui cleanup, and app termination does not leave workers running; update existing `test/dala_dev/tui/app_test.exs` expectations for intentional behavior changes.

## 7. Views and modal/output rendering

- [x] 7.1 Update header, navigation, detail, status, and footer rendering for focus styling, job/stream status, task metadata/command preview, error and empty states, and small-width handling; verify with view render tests for focused/unfocused panels, long/error/empty content, and small rects.
- [x] 7.2 Add rendering for argument/confirmation popups, scrollable Output/log view (visible cursor, follow/scroll/overflow indicators, bounded lines) and modal help overlay reflecting current keybindings; verify with render tests asserting popup/clear placement, viewport line selection for scroll positions, and help content.
- [x] 7.3 Update `DalaDev.Tui.Theme` status/prompt styling if needed and verify with theme tests; update help/footer text, keybinding/navigation/mouse/output sections of `guides/tui.md`, module docs, and new view seams in `AGENTS.md`.

## 8. Verification

- [x] 8.1 Run `mix test --exclude integration` and verify the full device-independent suite passes, including all new and updated TUI tests.
- [x] 8.2 Run `mix format --check-formatted` and `mix compile --warnings-as-errors`, and verify they pass with no warnings.
- [x] 8.3 Review TUI paths for blocking calls in event/render handlers, raw terminal output from jobs, unbounded buffers, and process/port leaks, recording confirmation in the change notes; if a TTY is available, smoke-launch `mix dala_dev.tui` and verify help, task prompt/cancel, refresh, output scrolling, and clean quit. (Reviewed code paths: no blocking work in render; refresh/inspect/task/log run in Runner workers; output bounded/sanitized; cancel/shutdown closes workers/ports. TTY smoke-launch not executed in this non-interactive run.)
- [x] 8.4 Run `openspec validate improve-tui-interaction` and verify the change artifacts validate successfully.
