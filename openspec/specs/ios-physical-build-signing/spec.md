# iOS Physical Build Signing Specification

## Purpose

Defines how physical iOS device builds resolve Apple signing identity and provisioning profile, including safe auto-selection and explicit overrides.

## Requirements

### Requirement: Explicit provisioning profile override is honored
The system SHALL use an explicitly selected provisioning profile UUID for a physical iOS device build when one is provided by project config (`ios_profile_uuid`) or by a deploy-time CLI override. When both are provided, the CLI override SHALL take precedence for that run. If the explicit UUID does not match an installed provisioning profile that can satisfy the build, the system SHALL fail with an actionable error that identifies the UUID and how to correct it.

#### Scenario: Configured profile UUID resolves the build
- **WHEN** a physical iOS device build runs and `ios_profile_uuid` is configured while multiple installed profiles match the bundle ID
- **THEN** the system selects the configured profile UUID instead of failing for multiple matches

#### Scenario: CLI override pins the profile for one run
- **WHEN** a physical iOS device deploy run provides a profile UUID override via CLI
- **THEN** the system uses that UUID for profile resolution for that run without requiring a config file change

#### Scenario: Explicit UUID is not usable
- **WHEN** a physical iOS device build provides an explicit profile UUID that does not match an installed usable profile for the build
- **THEN** the system fails with an actionable error that names the UUID and tells the user how to choose a valid installed profile

### Requirement: Equivalent matching profiles are auto-selected
When no explicit profile UUID is provided, the system SHALL auto-detect provisioning profiles for the bundle ID and prefer exact bundle-ID matches over wildcard matches. If more than one candidate remains and the remaining candidates are equivalent for the same bundle build (same application identifier and same team), the system SHALL select one deterministically, warn the user which profile was selected, list the other matching candidates, and show how to pin a profile explicitly.

#### Scenario: Duplicate wildcard profiles are resolved safely
- **WHEN** a physical iOS device build finds multiple wildcard provisioning profiles that match the bundle ID with the same application identifier and team and no explicit profile UUID is provided
- **THEN** the build continues using one deterministically selected profile and prints a warning that includes the selected profile and how to pin a different one

#### Scenario: Exact bundle match still wins over wildcard
- **WHEN** a physical iOS device build finds both an exact bundle-ID provisioning profile and wildcard provisioning profiles for the same build
- **THEN** the system prefers the exact bundle-ID profile candidate before considering wildcard candidates

### Requirement: Ambiguous provisioning profile matches fail clearly
The system SHALL fail the physical iOS device build when automatic profile resolution cannot make a safe single choice. The failure MUST list the matching candidate profiles and include explicit pinning instructions (`ios_profile_uuid` config and the deploy-time CLI override).

#### Scenario: Meaningfully different candidates remain
- **WHEN** a physical iOS device build finds multiple matching provisioning profile candidates that are not safely equivalent for automatic selection and no explicit profile UUID is provided
- **THEN** the system fails with an error that lists the matching profiles and tells the user how to pin the intended profile
