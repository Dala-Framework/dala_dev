# TUI Interaction Specification

## Purpose

Provides a responsive, interactive terminal dashboard for executing dala_dev tasks and device actions, inspecting output and logs, and navigating reliably with keyboard and mouse.

## Requirements

### Requirement: TUI actions run without blocking interaction
The system SHALL start task, device, refresh, inspect, and log-stream actions asynchronously so keyboard, mouse, and rendering remain responsive while work is in progress.

#### Scenario: Long-running action is in progress
- **WHEN** a developer triggers an action that does not complete immediately
- **THEN** the TUI continues to accept input and render updates, shows the action as in progress for the affected target or task, and applies the result when it completes

#### Scenario: Action fails
- **WHEN** an asynchronous action raises, exits, times out, or returns an error
- **THEN** the TUI remains usable, records the failure in the action output or log context, and shows an actionable status message

#### Scenario: Stale result arrives
- **WHEN** a result arrives for a request that has been superseded by a newer request or selection
- **THEN** the TUI ignores it and does not overwrite newer state or output

#### Scenario: Conflicting action is triggered
- **WHEN** a foreground task or device action is already running and the developer triggers another conflicting action
- **THEN** the TUI does not start a duplicate action and explains how to wait for or cancel the active one

### Requirement: Tasks can be parameterized and run from the TUI
The system SHALL let developers run supported `mix dala.*` tasks from the Tasks tab, showing the resolved invocation and requiring arguments or confirmation where appropriate.

#### Scenario: Task runs without extra input
- **WHEN** a developer selects a task that requires no arguments and no confirmation and presses Enter
- **THEN** the TUI starts the task and shows its running state and output context

#### Scenario: Task requires arguments
- **WHEN** a developer selects a task that needs additional arguments
- **THEN** the TUI prompts for those arguments, shows the full command before execution, supports editing and cancelling, and prevents starting while required input is missing

#### Scenario: Mutating task requires confirmation
- **WHEN** a developer selects a task classified as mutating or destructive
- **THEN** the TUI requires explicit confirmation showing the command and target, and cancelling leaves state unchanged with no task started

#### Scenario: Task cannot run inside the TUI
- **WHEN** a developer selects a task that cannot safely run inside the TUI, such as a long-lived interactive server
- **THEN** the TUI does not start it and displays the reason together with a shell command the developer can run instead

#### Scenario: Task output is captured
- **WHEN** a task finishes
- **THEN** the Output tab contains its captured stdout/stderr, exit status, duration, and success or failure status

### Requirement: Device actions use explicit targets and real workflows
The system SHALL execute deploy and log-stream actions for the selected device, showing the target context and real outcome instead of placeholder status text.

#### Scenario: Deploy selected device
- **WHEN** a developer confirms deploy on the Devices tab with a selected device
- **THEN** the TUI shows the selected target, runs the deploy workflow targeting that device identifier, and reports the per-target outcome with recovery guidance on failure

#### Scenario: Deploy with no device selected
- **WHEN** a developer triggers deploy without a selected device
- **THEN** the TUI shows an actionable error and starts no deploy

#### Scenario: Log stream starts
- **WHEN** a developer starts log streaming for a selected device
- **THEN** the TUI starts a live log stream scoped to that device and labels each entry with its source target

#### Scenario: Log stream stops
- **WHEN** a log stream is active and the developer stops it
- **THEN** the stream is stopped cleanly, its resources are released, and the status shows that it stopped

#### Scenario: Log stream fails or ends
- **WHEN** a log stream cannot start or ends unexpectedly
- **THEN** the TUI shows an actionable error or ended status without crashing and allows the developer to retry

### Requirement: Output and log panel is scrollable and bounded
The system SHALL present action output and live logs in a scrollable, bounded view with visible scroll and follow state.

#### Scenario: Scrolling long output
- **WHEN** output exceeds the viewport and the developer scrolls with keyboard or mouse wheel
- **THEN** the visible lines move within the valid range without crashing and the view indicates scroll position or overflow

#### Scenario: Following live logs
- **WHEN** a log stream appends entries while follow mode is active
- **THEN** the view tracks the newest entries, and once the developer scrolls away, new entries no longer move the viewport until follow is resumed

#### Scenario: Output buffer is bounded
- **WHEN** streamed output exceeds the configured buffer limit
- **THEN** the oldest entries are dropped while the newest are retained so memory use stays bounded

#### Scenario: Output is cleared
- **WHEN** the developer clears the output view
- **THEN** the view resets to its empty placeholder while active stream or job status remains visible

### Requirement: Navigation and focus stay consistent across changes
The system SHALL keep navigation selection, detail content, and focus styling consistent when switching tabs, moving through items, refreshing data, or when lists change.

#### Scenario: Tab switch selects a valid item
- **WHEN** the developer switches tabs
- **THEN** the highlighted navigation item is a valid selectable item for that tab and the detail panel reflects the highlighted item

#### Scenario: Refresh changes the selected item
- **WHEN** a refresh removes, adds, or reorders items around the current selection
- **THEN** the selection clamps to the nearest valid item or an empty placeholder without stale detail or a crash

#### Scenario: Task categories are skipped
- **WHEN** the developer moves through the Tasks list in either direction
- **THEN** category header rows are skipped, selection stops at list boundaries, and the detail panel shows the selected task

#### Scenario: Detail focus is visible
- **WHEN** focus moves between the navigation and detail panels
- **THEN** the focused panel is visually distinct and detail actions operate on the focused panel context

### Requirement: Keyboard, mouse, overlays, and prompts are predictable
The system SHALL provide predictable keyboard, mouse, modal, prompt, cancel, quit, and resize behavior.

#### Scenario: Help overlay is modal
- **WHEN** the help overlay is open
- **THEN** navigation and action shortcuts are suppressed, closing with `?`, `Esc`, or `Enter` returns to the previous state, and the help reflects current keybindings

#### Scenario: Prompt is cancelled
- **WHEN** an argument or confirmation prompt is open and the developer presses Esc
- **THEN** the prompt closes without starting an action or changing state

#### Scenario: Active action is cancelled or TUI quits
- **WHEN** an action or stream is running and the developer cancels or quits
- **THEN** the active work is stopped cleanly, the TUI remains usable after cancel, and quitting restores the terminal including mouse state

#### Scenario: Mouse interaction
- **WHEN** mouse input is available and the developer clicks a selectable row or tab or scrolls the wheel over the detail or output panel
- **THEN** selection, focus, or scroll state updates equivalently to the corresponding keyboard action

#### Scenario: Terminal is resized small
- **WHEN** the terminal is resized below the normal panel sizes
- **THEN** the layout recalculates without negative dimensions or crashes and essential panes remain renderable

### Requirement: Startup and backend failures degrade gracefully
The system SHALL start and remain interactive when discovery, remote queries, or external tools fail, showing actionable status or empty states instead of crashing.

#### Scenario: Device discovery fails
- **WHEN** device discovery raises or a required external tool is unavailable
- **THEN** the TUI still starts with the data it could load and displays an actionable error or hint in the relevant status or empty state

#### Scenario: Remote node query fails
- **WHEN** a remote node query fails or times out
- **THEN** that node is marked with an error and reason while other nodes remain usable and the UI stays responsive

#### Scenario: No targets are available
- **WHEN** no devices, tasks, or remote nodes are present
- **THEN** the relevant panes show placeholders and triggering an action shows an actionable message without crashing
