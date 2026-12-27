# Hot Deploy Workflow Specification

## Purpose

Make remote deploy and hot-update workflows understandable and safe by showing targets, progress, and actionable outcomes.

## Requirements

### Requirement: Deploy and hot-update targets are visible before execution
The system SHALL show the resolved device or node targets before performing a deploy or hot-update action.

#### Scenario: Multiple targets are available
- **WHEN** a developer starts a deploy or hot-update action and more than one target is available
- **THEN** the system shows the resolved target set and requires an explicit target choice or explicit all-target confirmation

#### Scenario: A single target is resolved
- **WHEN** only one target matches the request
- **THEN** the system shows the selected target before execution continues

### Requirement: Hot-update results report changed modules and failures
The system SHALL report which modules were updated, which targets succeeded, and which targets failed during a hot update.

#### Scenario: Hot update succeeds
- **WHEN** a hot update completes successfully
- **THEN** the system reports the updated module count or module names and the targets that accepted the update

#### Scenario: Hot update partially fails
- **WHEN** a hot update fails for one or more targets
- **THEN** the system reports per-target failure details and preserves the successful target results

### Requirement: Deploy failures include recovery guidance
The system SHALL provide actionable recovery guidance when a deploy or hot-update action fails.

#### Scenario: Target connection is lost during update
- **WHEN** a deploy or hot-update action fails due to an unreachable target or disconnected node
- **THEN** the system reports the failed target and suggests a recovery action such as reconnecting, redeploying, or retrying the update
