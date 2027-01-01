# Spec Delta

## ADDED Requirements

### Requirement: Doctor warns about missing launcher icon resources
Doctor SHALL report a non-fatal warning in the Project section when a project's manifest launcher icon references have no backing resource files, identifying the missing resource and how to generate it.

#### Scenario: Manifest launcher icon resource is missing
- **WHEN** doctor runs on a project whose manifest references a launcher icon resource (such as `@mipmap/ic_launcher`) that has no backing resource file in the Android resource directories
- **THEN** the Project section reports a non-fatal warning naming the missing launcher icon resource, with remediation pointing at `mix dala.icon` or `mix dala.install`

#### Scenario: Launcher icons are present
- **WHEN** doctor runs on a project whose manifest launcher icon references have backing resource files
- **THEN** the Project section reports no launcher-icon warning
