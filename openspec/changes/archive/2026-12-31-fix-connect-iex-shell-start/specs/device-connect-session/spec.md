# Spec Delta

## Purpose

Provide a reliable interactive shell handoff for `mix dala.connect` after device nodes are connected, including when the command is run from an existing IEx session.

## ADDED Requirements

### Requirement: Connect handoff preserves an active interactive shell
The system SHALL preserve an already-active IEx session when `mix dala.connect` completes device connection without `--no-iex`.

#### Scenario: Running connect from an active IEx session
- **WHEN** a developer runs `mix dala.connect` from an active IEx session and at least one device node connects
- **THEN** the system completes device connection setup without starting a second IEx session and leaves the existing IEx session usable

#### Scenario: Running connect without an active interactive shell
- **WHEN** a developer runs `mix dala.connect` without `--no-iex`, at least one device node connects, and no interactive IEx session is already active
- **THEN** the system either starts an interactive IEx shell or exits with actionable guidance to rerun with `iex -S mix dala.connect` and MUST NOT crash with an undefined-function error
