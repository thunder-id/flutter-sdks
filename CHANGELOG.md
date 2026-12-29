## 1.13.0

### 🚀 Features
* Switch organization units, on a backend through its ouSwitch endpoint and through the native SDKs by @brionmario in https://github.com/thunder-id/flutter-sdks/pull/74
* Add the ActiveSessions widget by @UdeshAthukorala in https://github.com/thunder-id/flutter-sdks/pull/91
* Move ThunderID Management feature capabilities (Groups, Roles, etc.) by @brionmario in https://github.com/thunder-id/flutter-sdks/pull/64
* Start the self attribute verification flow the server names by @PasinduYeshan in https://github.com/thunder-id/flutter-sdks/pull/95
* Add the Passkeys widget by @brionmario in https://github.com/thunder-id/flutter-sdks/pull/94
### ✨ Improvements
* BFF: baseUrl is the backend, and permissions come from the session by @brionmario in https://github.com/thunder-id/flutter-sdks/pull/62
### 🐛 Bug Fixes
* Write an agent's name through its attributes by @brionmario in https://github.com/thunder-id/flutter-sdks/pull/58

**Full Changelog**: https://github.com/thunder-id/flutter-sdks/compare/v1.12.0...v1.13.0

## 1.12.0

### ✨ Improvements
* Make baseUrl optional when the discovery URL is configured by @brionmario in https://github.com/thunder-id/flutter-sdks/pull/86


**Full Changelog**: https://github.com/thunder-id/flutter-sdks/compare/v1.11.0...v1.12.0

## 1.11.0

### 🚀 Features
* Add personal agent self-service by @sajitha-tj in https://github.com/thunder-id/flutter-sdks/pull/73

**Full Changelog**: https://github.com/thunder-id/flutter-sdks/compare/v1.10.0...v1.11.0

## 1.10.0

### 🚀 Features
* Add opt-in usage telemetry by @bhagyasakalanka in https://github.com/thunder-id/flutter-sdks/pull/76
### ✨ Improvements
* Name nested collection pages, add singular words, the event page and a default filter by @bhagyasakalanka in https://github.com/thunder-id/flutter-sdks/pull/84

**Full Changelog**: https://github.com/thunder-id/flutter-sdks/compare/v1.9.1...v1.10.0

## 1.9.1

### 🐛 Bug Fixes
* Report a failed passkey prompt to the flow by @KaveeshaPiumini in https://github.com/thunder-id/flutter-sdks/pull/79

**Full Changelog**: https://github.com/thunder-id/flutter-sdks/compare/v1.9.0...v1.9.1

## 1.9.0

- Let administrators send users a link to verify their email address

## 1.8.0

- Support hierarchical permissions in permission checks

## 1.7.0

- Add flow variables form and shared flow list components
- Support standard OpenID Connect providers for redirect sign-in
- Handle an expired flow execution in the sign-in and sign-up widgets
- Open attribute verification on its own page from the profile
- Move the native SDKs to the releases with attribute verification
- Let users verify their email address and mobile number from their account
- Limit group assignees to to group OU

## 1.6.0

- Let admin components run administration flows and lifecycle actions

## 1.5.0

-  List role assignment candidates from an organization unit
- Complete the management operations and add application components

## 1.4.0

- Add management operations for agents, groups, roles and users

## 1.3.0

- Sign in through the app's backend in the Flutter SDK
- Move the quickstart to the samples repository and add a playground

## 1.2.0

- Follow federated redirects in sign-up for account linking
- Render KEY_VALUE_LIST flow components and outlined secondary actions
- Point the README at the ThunderID contributing guide
- Implement ChangeCredential component in Flutter SDKs
- Redesign UserProfile component layout
- Block pull requests without a cross-SDK parity decision
- Point agent instructions at the SDK development specification
- Notify Google Chat when the nightly E2E run fails
- Retry a credential submission that lost its connection
- Make the E2E suite report honestly and survive dropped connections
- Harden the Flutter E2E flows against CI timing flakiness
- Add an end-to-end test suite for the Quickstart sample

## 1.1.0

- Enable self-service profile updates in Flutter SDKs

## 1.0.1

- Carry the whole claim set across the platform channel
- Rename ThunderIDSignIn/SignUpState classes to SignIn/SignUpState for consistency
- Fix stale SPM version pin and wire it into the bump automation
- Reuse a stable branch for native deps bump PRs
- Add DCO sign-off to native deps bump commit

## 1.0.0



## 0.1.2

- Guard against template injection via github.ref_name
- Fix release job failing on incidental unstaged tooling changes
- Zip and attach the Quickstart sample to GitHub releases

## 0.1.1

- Update native SDK dependencies and enhance README with installation instructions

## 0.1.0



## 0.0.3

- Ignore pub.dev's samples-vs-example warning during publish

## 0.0.2

- Update google_button.dart
- Update Google button glyph to the new gradient mark
- Update license headers and remove WSO2 references
- Revert version to 0.0.1 (v0.1.0 tag from the failed release run needs to be deleted)
- Split pub.dev publishing into a tag-triggered workflow
- [Release] flutter v0.1.0
- Fix pub.dev OIDC publishing in release workflow, revert version to 0.0.1
- [Release] flutter v0.1.0
- Add steps to get sample dependencies and create .env file in release workflow
- Add GitHub repository and issue tracker links to pubspec.yaml
- Implement passkey authentication and registration support for iOS and Android; update dependencies to stable versions
- Add passkey (WebAuthn) support (Android; iOS pending upstream SDK release)
- Apply suggestion from @brionmario
- Apply suggestion from @brionmario
- feat: support platform attestation in SDK and sample
- Enhance sign-in and sign-up flows with loading action ID tracking
- Add Bot Head, Brain, and Neural Net entity avatar icons
- Add support for embedded Avatars
- Implement federated options
- fix(android): resolve native SDK via JitPack, drop self-referential composite build
- fix(android): add Flutter engine artifacts repository
- fix(android): declare repositories for the android module's own dependency resolution
- fix(android): bump AGP to 8.11.1 to meet Flutter's minimum supported version
- Introduce vendor namespace support
- Inject `id` into components
- Improve the Quickstart sample
- Add `Flutter` SDK
- Initial commit

## 0.1.0

- Fix pub.dev OIDC publishing in release workflow, revert version to 0.0.1
- [Release] flutter v0.1.0
- Add steps to get sample dependencies and create .env file in release workflow
- Add GitHub repository and issue tracker links to pubspec.yaml
- Implement passkey authentication and registration support for iOS and Android; update dependencies to stable versions
- Add passkey (WebAuthn) support (Android; iOS pending upstream SDK release)
- Apply suggestion from @brionmario
- Apply suggestion from @brionmario
- feat: support platform attestation in SDK and sample
- Enhance sign-in and sign-up flows with loading action ID tracking
- Add Bot Head, Brain, and Neural Net entity avatar icons
- Add support for embedded Avatars
- Implement federated options
- fix(android): resolve native SDK via JitPack, drop self-referential composite build
- fix(android): add Flutter engine artifacts repository
- fix(android): declare repositories for the android module's own dependency resolution
- fix(android): bump AGP to 8.11.1 to meet Flutter's minimum supported version
- Introduce vendor namespace support
- Inject `id` into components
- Improve the Quickstart sample
- Add `Flutter` SDK
- Initial commit

