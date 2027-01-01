# Native Build Diagnostics Specification (Delta)

## ADDED Requirements

### Requirement: Missing Dala Android Rust libraries are handled before Gradle runs
Before invoking the Android Gradle build, the system SHALL ensure the Dala Rust static libraries required for the requested Android build targets are available. If a required library is missing and the configured Dala source and required build tools are available, the system SHALL build the missing library before continuing. If a required library is missing and cannot be built automatically, the system SHALL stop before the Gradle stage and report an actionable error diagnostic.

#### Scenario: Missing library is built automatically
- **WHEN** an Android native build starts and a required Dala Rust static library for a requested Android target is missing, but the configured Dala source and required Rust/Android build tools are available
- **THEN** the system builds the missing library for that target and continues to the Gradle build without a missing-library failure

#### Scenario: Missing library cannot be built automatically
- **WHEN** an Android native build starts and a required Dala Rust static library is missing, but the configured Dala source or a required build tool is unavailable
- **THEN** the build fails before the Gradle stage with an error that names the missing library and expected location and provides remediation that includes the exact command or prerequisite needed to produce it

#### Scenario: Required libraries already present
- **WHEN** an Android native build starts and the required Dala Rust static libraries for the requested Android targets are already present
- **THEN** the system proceeds to the Gradle build without rebuilding those libraries
