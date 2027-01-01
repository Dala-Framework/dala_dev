# Spec Delta

## ADDED Requirements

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
