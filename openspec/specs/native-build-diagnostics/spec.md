# Native Build Diagnostics Specification

## Purpose

Make native Android and iOS builds observable and recoverable by returning structured per-platform outcomes and turning external build failures into classified, actionable diagnostics with preserved logs.

## Requirements

### Requirement: Native builds return per-platform structured outcomes
A native build SHALL produce one structured result per requested platform containing the platform, status (`ok`, `error`, or `skipped`), completed stage, and diagnostic details instead of only a boolean aggregate.

#### Scenario: One platform succeeds and another fails
- **WHEN** Android completes and iOS fails during a build targeting both platforms
- **THEN** the build result identifies Android as succeeded and iOS as failed with its failed stage and error details, and the overall build is not reported as successful

#### Scenario: Skipped target is distinguished from success
- **WHEN** a platform is skipped because its toolchain or project scaffold is unavailable
- **THEN** the result records that platform as skipped with the reason rather than omitting it or reporting an unqualified success

### Requirement: Build failures conserve output and report evidence
When a native build command fails, the system SHALL write the full output to a log artifact and include the exit code, a bounded relevant excerpt, and the artifact path in the failure diagnostic.

#### Scenario: Gradle failure reports task and log path
- **WHEN** the Android Gradle build exits non-zero
- **THEN** the failure diagnostic reports the Gradle task and command, the exit code, the relevant error excerpt, and a path to the full log

#### Scenario: iOS build script failure reports excerpt and log path
- **WHEN** `ios/build.sh` or the physical-device build script exits non-zero
- **THEN** the failure diagnostic reports the exiting script, exit code, relevant output excerpt, and a path to the full log

### Requirement: Known build failures include classified remediation
The system SHALL classify common native build failures and return a specific remediation, falling back to a generic diagnostic with the rerun command and log path when the cause is not recognized.

#### Scenario: Android SDK or Java problem is classified
- **WHEN** Gradle fails because the Android SDK, `local.properties`, or Java version is missing or invalid
- **THEN** the diagnostic names the cause and recommends the specific fix such as setting `ANDROID_HOME`, running `mix dala.install`, or installing a supported JDK

#### Scenario: Xcode signing or provisioning problem is classified
- **WHEN** an iOS build fails with a signing, provisioning profile, or Xcode version error
- **THEN** the diagnostic includes the relevant Apple error text and the available remediation such as updating Xcode or fixing `dala.exs` signing configuration

#### Scenario: Unrecognized failure still gives next steps
- **WHEN** a native build fails for a cause the classifier does not recognize
- **THEN** the diagnostic preserves the output excerpt and log path and gives the exact command to rerun the failing build step

### Requirement: Native builds can run as a standalone command
The system SHALL provide a standalone native build command that builds requested native targets without deploying BEAMs. The command SHALL support the same platform selection and reporting modes as native deploy (`--android`, `--ios`, device/target selection where applicable, `--json`, `--quiet`, `--verbose`) and SHALL return structured per-target results.

#### Scenario: Standalone build reports per-target results
- **WHEN** a user runs the standalone native build command for one or more platforms
- **THEN** the command reports each requested target outcome with platform, target, status, stage, diagnostics, and log path, and exits non-zero when any target fails

#### Scenario: Standalone build JSON output is machine-readable
- **WHEN** a user runs the standalone native build command with `--json`
- **THEN** standard output is a single JSON document containing build results and diagnostics and no human progress text

### Requirement: Build artifact creation can run without device installation
The system SHALL allow native build artifact creation to complete without requiring a connected device when device installation is not requested. Device installation and device-side runtime provisioning SHALL be reported as separate stages from artifact compilation/signing.

#### Scenario: Android debug artifact builds without a connected device
- **WHEN** a user runs a standalone Android debug build and no Android device is selected for installation
- **THEN** the build completes after producing the debug APK artifact, does not fail solely because no device is connected, and reports the artifact result

#### Scenario: Requested device installation is reported separately
- **WHEN** a native build completes artifact creation and then a requested device install or runtime-provisioning step fails
- **THEN** the result reports artifact build success or completion as appropriate and reports the install/provisioning failure as a distinct failed stage with device and remediation details

### Requirement: Skips and install failures cannot masquerade as success
A native build SHALL not report overall success when an explicitly requested platform cannot be built. When device installation or device-side runtime provisioning is requested for a built artifact, the build SHALL not report overall success if that install/provisioning step fails for a targeted device.

#### Scenario: Explicit platform lacks its toolchain
- **WHEN** a user explicitly requests Android or iOS and that platform's toolchain is unavailable
- **THEN** the build reports an error for that platform with remediation and exits non-zero instead of skipping silently as success

#### Scenario: APK installation fails on a target device
- **WHEN** the APK builds but installation or runtime provisioning fails for one or more targeted Android devices during a build flow that requested device installation
- **THEN** the result reports an error for those devices with the failing stage and reason and does not report a successful build

#### Scenario: Build-only run has no install failure
- **WHEN** a user runs a build-only native build and artifact creation succeeds
- **THEN** the build reports success without attempting device installation or device runtime provisioning

### Requirement: Build results are available in machine-readable output
Native build results and their diagnostics SHALL be included in the structured JSON summary produced by the invoking command.

#### Scenario: JSON includes build outcomes and log paths
- **WHEN** a user runs a deploy with `--native --json` and a build fails
- **THEN** the JSON output contains the per-platform build status, stage, diagnostics, remediation, and log artifact paths

### Requirement: Android build failures are classified by their actual cause
When an Android Gradle build fails, the reported cause SHALL reflect the actual failure found in the build output. The failure classification SHALL NOT claim a Java/JDK problem unless the output contains Java-specific error evidence.

#### Scenario: Standard daemon banner does not produce a Java diagnosis
- **WHEN** a Gradle build invoked in no-daemon mode fails for a non-Java reason, and its output includes the standard daemon banner referencing "JVM settings" and the Gradle documentation URL
- **THEN** the failure diagnostic does not classify the failure as a Java/JDK problem and its remediation does not direct the user to install or reconfigure a JDK

#### Scenario: Genuine Java failures still report Java
- **WHEN** the build output contains an explicit JDK error such as "Unsupported class file major version", "could not determine java version", or "no java runtime"
- **THEN** the failure diagnostic classifies the failure as a Java/JDK problem and provides JDK-focused remediation

### Requirement: Missing Android resources are reported with actionable remediation
When the Android build fails because a referenced resource cannot be linked, the failure diagnostic SHALL name the missing resource and provide remediation for it.

#### Scenario: Missing launcher icon resource
- **WHEN** the build output contains an Android resource linking error for a launcher icon resource, such as "resource mipmap/ic_launcher ... not found"
- **THEN** the failure diagnostic identifies the launcher icon resource by name and its remediation includes generating app icons via `mix dala.icon` or regenerating project scaffolding via `mix dala.install`

#### Scenario: Other missing resource
- **WHEN** the build output contains an Android resource linking error for a resource that is not a launcher icon
- **THEN** the failure diagnostic names that resource and directs the user to add it to the project's Android resources

### Requirement: Launcher icon resources are validated before the Gradle build runs
The Android native build pipeline SHALL detect a missing launcher icon resource before invoking Gradle, and fail fast with an actionable diagnostic instead of running the build to discover it.

#### Scenario: Build fails fast when the launcher icon resource is missing
- **WHEN** a native Android build runs on a project whose manifest references a launcher icon resource (such as `@mipmap/ic_launcher` or `@mipmap/ic_launcher_round`) that has no backing resource file in the Android resource directories
- **THEN** the build stops before the Gradle stage with an error naming the missing resource and remediation for generating launcher icons

#### Scenario: Build proceeds when launcher icons exist
- **WHEN** a project's manifest launcher icon references have backing resource files in the Android resource directories
- **THEN** the native Android build proceeds to the Gradle stage without an icon-related failure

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
