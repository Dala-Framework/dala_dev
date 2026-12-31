# Tasks

## 1. Connect shell handoff fix

- [x] 1.1 Add a focused `test/mix/tasks/dala.connect_test.exs` covering connect handoff behavior: when IEx is already started the task completes without invoking an extra IEx start, and when no automatic IEx start path is available the task emits actionable `iex -S mix dala.connect` guidance without crashing; verify the test file exists and the new cases run with `mix test test/mix/tasks/dala.connect_test.exs`.
- [x] 1.2 Update `lib/mix/tasks/dala.connect.ex` to skip shell-start handoff when `IEx.started?()` is true and to use a guarded fallback that gives actionable `iex -S mix dala.connect` guidance when IEx is not started and no callable start path is available, preserving the existing `:iex_start` hook and `--no-iex` behavior; verify `mix test test/mix/tasks/dala.connect_test.exs` passes.

## 2. Verification

- [x] 2.1 Run `mix compile --warnings-as-errors` and `mix test test/mix/tasks/dala.connect_test.exs` to confirm the fix compiles cleanly and the focused regression tests pass.

## Workflow follow-up

- When ready, apply this change in a separate implementation step (code changes are not part of this proposal workflow).
- Archive the change after the implementation/review requirements are satisfied.
