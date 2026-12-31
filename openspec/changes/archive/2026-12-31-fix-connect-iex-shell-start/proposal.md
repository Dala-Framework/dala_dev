# Proposal

## Why

`mix dala.connect` crashes at the final "hand off to IEx" step on Elixir 1.20.5 (`UndefinedFunctionError: function IEx.start/0 is undefined or private`). The reported case is `iex -S mix dala.connect`, where an IEx session is already running; the task still tries to start IEx again via a private/unexported `IEx.start/0`, so device setup succeeds but the command exits with an error instead of leaving the user in a usable connected shell.

## What Changes

- Detect when IEx is already started and skip the IEx-start handoff so `iex -S mix dala.connect` keeps the existing interactive session after devices are connected.
- Make the non-IEx fallback safe on Elixir versions where `IEx.start/0` is not publicly callable, returning a clear actionable message to re-run with `iex -S mix dala.connect` instead of crashing.
- Preserve the existing `:iex_start` hook seam and the `--no-iex` behavior.
- Add/adjust focused tests for the connect task shell handoff behavior.

## Capabilities

### New Capabilities

- `device-connect-session`: Interactive device-connection session handoff for `mix dala.connect`, including safe behavior when invoked inside an already-running IEx session.

### Modified Capabilities

<!-- None. No existing spec covers mix dala.connect shell handoff behavior. -->

## Impact

- Affected code: `lib/mix/tasks/dala.connect.ex` (IEx handoff path).
- Affected tests: add a focused connect-task test (no existing `dala.connect` task test currently).
- Dependencies/APIs: IEx runtime API compatibility (Elixir 1.20+ private `IEx.start/0`); no new deps.
- User-visible behavior: `iex -S mix dala.connect` no longer crashes after successful device connection; plain `mix dala.connect` on runtimes without a callable `IEx.start/0` fails with guidance instead of an undefined-function crash.
