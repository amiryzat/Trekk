# Version history

The app version lives in `Trekk.xcodeproj/project.xcproj`:
`MARKETING_VERSION` (the user-facing version) and `CURRENT_PROJECT_VERSION` (the build number).

**Rule:** when a change is merged to `main`, add an entry below. Bump `CURRENT_PROJECT_VERSION` for every build installed on a device. Bump `MARKETING_VERSION` only when the user asks for a new version.

## Current

- **Version:** 1.0 (build 1)
- **Phase:** 1, core manual tracker (FR1)
- **Head:** see `git log -1`

## History

### 1.0 (build 1), Phase 1 in progress

- `5af49d5` Point the Add transaction UI test at the tab bar
- `32839c2` Add transaction moves into the tab bar (centre +); More tab added (placeholder)
- `b37008b` Hide the amount hint while a decimal point is being typed
- `18469d8` Amount input stops at two decimal places
- `f3ff9a3` Phase 1 manual tracker app; bundle ID `com.amiryzat.trekk`
- `4372654` Money Tracker PRD v0.1 and working-method skill
