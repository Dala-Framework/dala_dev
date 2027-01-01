# mix-task-help Specification

## Purpose

Provide a consistent, non-destructive short help guide for every Mix task in this repository so users can quickly see how to use a task before running it.

## Requirements

### Requirement: Mix tasks accept help flags
Every Mix task in this repository SHALL recognize `-h` and `--help` as help requests.

#### Scenario: User passes -h
- **WHEN** a user invokes any repository Mix task with `-h`
- **THEN** the task treats the invocation as a help request

#### Scenario: User passes --help
- **WHEN** a user invokes any repository Mix task with `--help`
- **THEN** the task treats the invocation as a help request

### Requirement: Help request shows short task guide
When a help request is recognized, the task SHALL print a short guide for that same Mix task. The guide SHALL include a help summary and at least one usage example for that task.

#### Scenario: Help output includes summary and example
- **WHEN** a user invokes a repository Mix task with `-h` or `--help`
- **THEN** the output includes that task's help summary
- **THEN** the output includes at least one usage example for that task

#### Scenario: Guide is task-specific
- **WHEN** a user invokes `mix dala.deploy -h` and a different task such as `mix dala.devices -h`
- **THEN** each invocation shows the guide for the invoked task
- **THEN** neither invocation shows the other task's guide as its own

### Requirement: Help request does not run task work
When a help request is recognized, the task SHALL show the short guide only and SHALL NOT execute the task's normal work.

#### Scenario: No normal side effects on help
- **WHEN** a user invokes any repository Mix task with `-h` or `--help`
- **THEN** the task does not perform its normal actions (such as build, deploy, connect, device mutation, file transfer, or server startup)
- **THEN** the task exits after showing the short guide

#### Scenario: Help takes precedence over other arguments
- **WHEN** a user invokes a repository Mix task with `-h` or `--help` together with other arguments
- **THEN** the task shows the short guide
- **THEN** the task does not execute the normal command path for those arguments
