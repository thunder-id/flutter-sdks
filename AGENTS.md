# ThunderID Flutter SDK — Agent Instructions

## Project overview

Flutter plugin providing the ThunderID authentication SDK (`thunderid_flutter`). Bridges to native iOS (`ThunderID` Swift SDK) and Android (`dev.thunderid:android`) via a `MethodChannel`. The Quickstart demo app lives in the samples repository at [`quickstarts/quickstart-flutter`](https://github.com/thunder-id/samples/tree/main/quickstarts/quickstart-flutter). The [`playground/`](playground/README.md) app exercises every SDK capability and widget against this checkout (`thunderid_flutter: path: ..`).

## SDK development specification

Every change to this SDK goes through the ThunderID SDK development specification. It is
maintained in the product repository and governs all four SDK repositories, so it is linked
here rather than copied.

- [SDK development specification](https://github.com/thunder-id/thunderid/blob/main/docs-internals/sdk-development/spec.md):
  the contract this SDK implements. Layering, operational modes, configuration keys, client
  surface, error model, security floor, platform packaging, testing, and the cross-SDK parity
  rules.
- [SDK threat model](https://github.com/thunder-id/thunderid/blob/main/docs-internals/sdk-development/threat-model.md):
  the security posture the specification's floor comes from.
- [`sdk-development` skill](https://github.com/thunder-id/thunderid/blob/main/.agent/skills/sdk-development/SKILL.md):
  loads both documents and drives the work, from locating the SDK checkouts through validation
  to raising the linked pull requests.

Read the specification before adding or changing an operation, configuration key, error, or UI
component. A capability that lands here usually needs to land in the sibling SDKs too, and the
pull request has to answer that question either way, by linking the sibling pull requests or
by saying why they are not needed.

## Skills

- [Handle a Security Report](.agent/skills/handle-security-report/SKILL.md) — Take a vulnerability from report
  to published advisory without disclosing it early: where to file, fixing in a private fork, the advisory's
  title and fields, and publishing. Use when a vulnerability report arrives, when you find one, or when
  writing a security advisory.
- [SDK Security Review](.agent/skills/sdk-security-review/SKILL.md) — Review the changes since the last release
  for security problems. Use before cutting a release or when asked for a security review of a branch or
  pull request.
- [Repo Banner](https://github.com/thunder-id/thunderid/blob/main/.agent/skills/repo-banner/SKILL.md) — Create or update the README banner of this repo.
  The banners are listed in [.github/banners.json](.github/banners.json) and rendered to
  `.github/assets/banners/` from the design every ThunderID repository shares. The design and the renderer
  are the skill in `thunder-id/thunderid`; install it with `npx skills add thunder-id/thunderid --skill repo-banner`.
  Use when a banner needs new copy or a new logo, or a new package needs one. Never edit a PNG by hand.

## Vendor naming rules

The SDK is white-labelable: a consuming app can override the brand/vendor namespace via `ThunderIDConfig.vendor`, so storage keys, log tags, and similar runtime names shouldn't be pinned to one brand.

- Do not hardcode the literal `thunderid`/`ThunderID`/`THUNDERID` (any casing) when building a runtime key/name that a consumer's `vendor` override should control — platform-channel storage keys, log tags, and the like.
- It's fine for **entry point file/package names** (e.g. `thunderid_flutter.dart`, `thunderid_client.dart`, `thunderid_provider.dart`) and types whose purpose IS to represent the SDK itself (e.g. `ThunderIDClient`, `ThunderIDProvider`) to carry the name. That's a fixed identity, not a per-tenant value. Don't flag those.
- Avoiding the vendor name entirely is the best outcome, when the brand prefix isn't actually load-bearing.
- When a brand-scoped namespace is genuinely required, resolve it from `config.vendor` (which already defaults to `'thunderid'`) instead of hardcoding a literal. If the same default-resolution logic starts appearing in more than one place, extract a small shared helper rather than repeating the literal default. Remember this may need bridging through the platform channel since this package delegates to native iOS/Android SDKs.

## README

Keep the README minimal, with these sections in this order and nothing else: the banner, a one-sentence
description, Installation, Quickstart, APIs (a link to the API reference in the docs), Contributing and License.
Guides, configuration and API details belong in the docs at [thunderid.dev](https://thunderid.dev), not in the README.

## Build & test

```bash
# Fetch dependencies
flutter pub get

# Run static analysis (must pass before any PR)
flutter analyze

# Run unit tests
flutter test

# Fetch the Quickstart sample into tests/e2e/.samples, pointed at this checkout,
# then build it (Android debug APK)
tests/e2e/scripts/prepare-sample.sh
cd tests/e2e/.samples/quickstarts/quickstart-flutter && cp .env.example .env && flutter build apk --debug

# Analyze and build the playground app (it has its own pubspec and analysis_options,
# and the root analyzer excludes it)
cd playground && cp .env.example .env && flutter pub get && flutter analyze && flutter build apk --debug
```

When you add or change a public API or widget, update the playground too: add or adjust the
capability check in `playground/lib/src/checks.dart` or the story in `playground/lib/src/stories.dart`.

## `flutter analyze` compliance (required)

All code **must pass `flutter analyze` with zero errors**. The CI `lint` job runs this check on every PR and treats any violation as a build failure.

Configuration: `flutter_lints` ^3.0.0 via `analysis_options.yaml`. Key rules enforced:

| Rule | What to do |
|---|---|
| `require_trailing_commas` | Trailing comma required on the last element of multi-line argument lists and declarations. |
| `prefer_const_constructors` | Use `const` constructors wherever possible. |
| `prefer_single_quotes` | Use single quotes for string literals. |
| `prefer_final_fields` | Declare fields `final` unless mutation is required. |
| `avoid_dynamic_calls` | Do not call methods on `dynamic`-typed values without casting. |
| `always_declare_return_types` | Every function and method must have an explicit return type. |
| `directives_ordering` | Sort `import` directives alphabetically; dart: first, package: second, relative last. |

### Practical checklist before finishing any change

1. Run `flutter analyze` locally and fix every reported issue.
2. Add trailing commas to multi-line argument lists and declarations.
3. Prefer `const` constructors and `const` variables wherever the value is compile-time constant.
4. Use single quotes for all string literals.
5. Declare return types on every function and method.
6. Sort imports: `dart:` → `package:` → relative, each group alphabetically.
7. If a new file grows past ~400 lines, consider splitting it.

## File layout

```
lib/
  thunderid_flutter.dart        Public API barrel export
  src/
    thunderid_client.dart       Core SDK client
    channel/
      thunderid_channel.dart    MethodChannel bridge (dev.thunderid/sdk)
    models/                     Data models & error types
      thunderid_config.dart     SDK init config
      thunderid_error.dart      ThunderIDErrorCode enum, IAMException, IAMApiException (+ serverError),
                                AdministrationFlowError
      user.dart                 OAuth2 user claims
      user_profile.dart         Detailed profile
      token_response.dart       Token exchange result
      token_exchange_config.dart Token swap config
      flow_models.dart          FlowType, FlowStatus, embedded-flow types
      sign_in_options.dart      Optional sign-in customization (incl. organizationUnitId)
      ciba.dart                 CIBA request options and response
      device_authorization.dart Device authorization (RFC 8628) device-side result
      account/organization_unit.dart  Accessible and current organization units
      sign_out_options.dart     Optional sign-out customization
      preferences.dart          ThemePreferences + I18nPreferences
    i18n/
      thunderid_i18n.dart       Locale resolution chain
      default_strings.dart      Built-in English strings (the key set every locale translates)
      built_in_strings.dart     Shipped locales (the JS SDK's set) and the built-in bundle lookup
      translations/             One bundle per shipped non-English locale (fr_fr.dart, ja_jp.dart, ...)
    flow_template_resolver.dart Embedded-flow URL builder
    api/account/                The signed-in user's own data over HTTP (organization_units.dart: /users/me/ous)
    api/auth/                   Auth flows and reads the Dart layer runs itself (device_grant_flow.dart:
                                verifyDeviceCode; authorization_details_types.dart: the RFC 9396 types)
    api/management/             Management operations (users, user types, groups, roles, agents,
                                agent types, applications, and the resource families below)
      thunderid_management_client.dart  CRUD + relationship operations over HTTP, administrationMode
      management_collection.dart        URL resolution + send shared by the client and its extensions
      administration_flows.dart         Administration flow operations (resolve, find, execute, run)
      account_lifecycle.dart            Flow-only suspend/unsuspend/unlock for users, agents, applications
      organization_units.dart, resource_servers.dart, connections.dart, flows.dart,
      notification_templates.dart, design.dart, translations.dart, server_config.dart,
      gateways.dart, variables.dart, configuration.dart, sharing.dart,
      credential_configurations.dart, presentation_definitions.dart, client_registrations.dart,
      projects.dart, authorization_detail_types.dart
                                        One extension on ThunderIDManagementClient per resource family
      secrets.dart                      Secret generation + delegated-agent rule (package-internal)
      management_transport.dart         ManagementFetcher + default authenticated transport
      permissions.dart                  getTokenPermissions / hasPermission
      management_display.dart           toManagementErrorMessage / resolveManagedIdentityName
    models/management/          ManagedUser, Group, Role, Agent, Application, entity types,
                                administration constants, ManagementPage, and one model file per
                                resource family (organization_unit.dart, connection.dart, ...)
    state/                      ResourceQuery/ResourceMutation notifiers, ManagementResources
      hierarchy_resources.dart  Project, organization unit and sharing policy queries and mutations
    components/                 Grouped by function; test/components/ mirrors this layout
      thunderid_provider.dart   State provider (InheritedWidget root), shared by every group; holds the
                                current project (currentProject / setCurrentProject, in memory)
      auth/                     Sign-in, sign-up and redirect handling
        sign_in.dart            Embedded sign-in form
        sign_up.dart            Embedded sign-up form
        callback.dart           OAuth2 redirect handler
        federated_redirect.dart Federated (social) redirect step shared by SignIn and SignUp
        device_grant.dart       DeviceGrant: the user side of device authorization (verifyDeviceCode)
        buttons/                SignIn/SignUp/SignOutButton and the social/passkey provider buttons
        flow/                   Flow-step rendering (FlowForm: fields, error banner, key-value list, ...)
        guards/                 SignedIn, SignedOut, Loading
      account/                  The signed-in user's own widgets (UserObject, UserAvatar,
                                UserDropdown, UserProfile, ChangeCredential, OrganizationUnitSwitcher)
      management/               Management components (UserList, GroupMembers, RoleAssignments, ...)
        projects/               ProjectList, ProjectCreate, ProjectDetails, ProjectSwitcher
        organization_units/     OrganizationUnitList, OrganizationUnitCreate, OrganizationUnitDetails
        sharing/                SharingPolicies (users, applications, roles, flows) and its parts
        internal/               Plumbing shared only by the management components
      common/                   LanguageSwitcher and the logo/ branding widgets (ThunderIDLogo, AvatarLogo)
      internal/                 Plumbing shared by more than one widget (account_style.dart)
android/                        Kotlin method channel handler (JVM 17, minSdk 26)
ios/Classes/                    Swift method channel handler (iOS 16+)
test/                           Unit tests (flutter_test + mockito); widget tests live under test/components/
tests/e2e/                      Maestro E2E suite; fetches the Quickstart sample from thunder-id/samples
playground/                     Development app (checks, component explorer, session, logs) built from this checkout
pubspec.yaml                    SDK package manifest
analysis_options.yaml           Lint configuration
```

## Architecture

- **Layer 1 — Client** (`thunderid_client.dart`): public Dart API — initialization, auth flows, token management, user/profile access. Delegates all protocol logic to native SDKs. The exceptions are the management operations (`api/management/`) and the account data layer (`api/account/`), which call the server from Dart with the access token the native SDK hands out, so `http.fetcher` can replace their transport, and the user side of device authorization (`api/auth/`), which runs the `DEVICE_GRANT` flow from Dart without a token. An operation that needs a native capability the pinned native SDK lacks is refused in the channel handler with `OPERATION_NOT_SUPPORTED`, never silently dropped.
- **Layer 2 — Channel** (`channel/thunderid_channel.dart`): `MethodChannel('dev.thunderid/sdk')` bridge. Converts `PlatformException` → `IAMException` and handles typed deserialization.
- **Layer 3 — Widgets** (`components/`): Flutter UI components built on `InheritedWidget` (`ThunderIDProvider`).
- **Layer 4 — Sample** ([`thunder-id/samples` `quickstarts/quickstart-flutter`](https://github.com/thunder-id/samples/tree/main/quickstarts/quickstart-flutter)): standalone demo app that depends on the published SDK. `tests/e2e/scripts/prepare-sample.sh` fetches it and overrides that dependency with this checkout.

Every widget ships in two variants:
- **Styled** — opinionated Material 3 defaults (e.g. `SignInButton`).
- **Base** — takes its data and callbacks as parameters, with no SDK state (e.g. `BaseSignInButton`).

Both variants also accept a custom render. See [Adding or changing a component](#adding-or-changing-a-component).

## Adding or changing a component

The [SDK development specification](https://github.com/thunder-id/thunderid/blob/main/docs-internals/sdk-development/spec.md) (UI) is the contract. In practice, every component:

1. **Lives in its functional group:** `auth/` (sign-in, sign-up, recovery, invites, callback, with `buttons/`, `flow/` and `guards/` inside), `account/` (the signed-in user's own data), `admin/` (management), or `common/` (shared across groups, such as the language switcher and branding). Primitives and the data layer keep their own folders.
2. **Ships a styled variant and a `Base` variant.** `Base` takes its data and callbacks as parameters, with no SDK state, so an app can drive it itself (e.g. `BaseUserList`).
3. **Accepts a custom render on both variants.** Passing it replaces the built-in UI, while the component keeps its data loading, state and actions. The mechanism is the platform's own:
   - Flutter: an optional `builder`, the same pattern as `BaseSignIn`.
   It receives everything needed to draw the component: rows, columns, paging (`limit`, `offset`, `totalResults`, page change) and selection for a list; values, setters, submit and validity for a form; the record and the actions the app has allowed for a details, members, assignments or permissions view; plus loading and error state. Behaviour the specification requires still holds under a custom render: data-changing actions are off unless the app turns them on, a delete asks for confirmation, and server errors appear as translated messages.
4. **Takes every string from the translation bundle**, in every shipped locale: add the English
   string to `i18n/default_strings.dart` and its translation to every bundle under
   `i18n/translations/` (reuse the JavaScript SDK's translation when it has the same key or the
   same English text). `test/i18n_test.dart` fails on a key a locale lacks.
5. **Tags elements rendered from a server-described flow step** with `thunderid-field-<id>` and `thunderid-action-<ref>`.
6. **Has tests** for the built-in UI and for a custom render (`flutter test` widget tests).
7. **Has a playground story,** including a **Custom rendering** variant drawn with the platform's own UI toolkit, and a capability check if it calls the server.

A component that changes here usually needs the same change in the sibling SDKs. See the parity rules in the specification.

## Samples

The quickstarts and integration samples live in [thunder-id/samples](https://github.com/thunder-id/samples), and every sample uses the latest release of this SDK: each sample declares `thunderid_flutter: ^<latest release>`. Do not pin a sample to an older release. The samples keep no compatibility with earlier releases either, so there are no fallback settings, aliased variables or notes for older versions. A release that changes what a sample relies on therefore breaks the sample at its next install. Before raising a pull request, check every sample that uses this SDK:

- **A sample stops compiling or behaving the same** (a renamed type or package, a changed signature, a moved default): raise a samples pull request that changes the sample for the release that carries this change, without keeping the old behaviour working beside it. Keep it as a draft until that release is out. Then move the samples to the release, as the samples repository's [SDK versions](https://github.com/thunder-id/samples/blob/main/AGENTS.md#sdk-versions) rules describe, and mark it ready.
- **The change adds something a sample exists to show** (a self-service capability for `self-service/myaccount-react`, a management component or operation for `management/admin-react`, a new sign-in option for the quickstarts): update that sample in the same samples pull request, so it demonstrates the new capability rather than working around its absence.
- Link the samples pull request from this pull request's **Related PRs**, or say why no sample is affected.

## Pull request labels

Every pull request carries one label that says what kind of change it is. The `🔎 PR Check / 🏷️ Check PR Labels` check fails without one, and the release notes and the CHANGELOG.md are grouped by it (see `.github/release.yml`). Pick the label from what someone using the SDK would notice:

| Label | Use it for | Release notes section |
|---|---|---|
| `Type/New Feature` | Something that wasn't there before: an operation, component, configuration key or option | 🚀 Features |
| `Type/Improvement` | Something that exists, made better: behaviour, performance, error messages, accessibility, a dependency bump users notice | ✨ Improvements |
| `Type/Bug` | A fix for behaviour that was wrong | 🐛 Bug Fixes |
| `skip-changelog` | A change users never see: CI and release tooling, tests, the playground, agent instructions, and docs that live only in this repository | Left out |

- When a pull request is a breaking change, also add `breaking change`, and fill in the pull request's Breaking Changes section. It is listed under ⚠️ Breaking Changes.
- The label also sets the version bump. After a merge, the 🚀 Release workflow opens or updates the release pull request (`[Release] [GitHub Action] [<branch>] Release …`), from the automation bot's fork, with the next version and its CHANGELOG.md entry: `breaking change` is a major, `Type/New Feature` a minor, `Type/Bug` and `Type/Improvement` a patch, and `skip-changelog` releases nothing when it is the only one of these labels (a type label wins over it). A pull request with none of these is a patch. Merging the release pull request tags the version (`v1.13.0`) and creates its GitHub release; the tag publishes it to pub.dev (`publish.yml`). If the pub.dev upload fails, re-run that tag's failed `Publish to pub.dev` run; running 🚀 Release again only retries the tag and the GitHub release. Never change the version (`pubspec.yaml`, `ios/thunderid_flutter.podspec` and `android/build.gradle`) or CHANGELOG.md by hand; the `🔎 Release Check` fails if you do. Changes only to CI, agent files, the playground, the E2E tests release nothing (the `ignore` list in `.github/release.json`).
- A major release needs two approvals on its release pull request.
- Work for the next major (anything that only works with the next ThunderID major, or breaks the SDK) goes to the `next` branch: open the pull request against `next`. `next` is `main` plus that work. Every release run on `main` updates a `Sync main into next` pull request; merge it with a merge commit, not a squash. Releases from `next` are prereleases: `2.0.0-next.0`, then `-next.1`. They are GitHub prereleases, never the latest release, and pub.dev never resolves a prerelease unless asked for one. For the major itself, create the `1.x` maintenance branch from `main`, then merge `next` into `main`, and the release pull request on `main` releases the stable version.
- To fix an older release, create a maintenance branch with the 🌿 Create Maintenance Branch workflow: `1.x` for a major, or `1.20.x` for a minor. Fix it on `main` and add the `backport <branch>` label (for example `backport 1.x`), which opens the same change against that branch once merged (for a pull request already merged, add the label and run the 🍒 Backport workflow by hand with its number), or open the fix against the branch directly if it only applies there. The branch gets its own release pull request, which takes only the bumps the branch allows (patches and minors on `1.x`, patches on `1.20.x`).
- When a change mixes kinds, pick the label that matters most to someone upgrading.
- Add the label when raising the pull request (`gh pr create --label "Type/Bug"`), or later with `gh pr edit <number> --add-label "Type/Bug"`.
- If the check ran before the label was added, re-running it fails again, because it replays the original event. Remove and re-add the label to start a fresh run.

## Code style

- Dart 3.2+, Flutter 3.16+; full null safety (`?`, `??`, `!`).
- No external state management framework — use `InheritedWidget` (`ThunderIDProvider.of(context)`) for state access.
- All async methods return `Future`; no `Stream`s in the public API.
- Error handling uses the typed `ThunderIDErrorCode` enum and `IAMException`.
- Mark implementation details `_private`; expose only intentional public API.
- Minimum tap targets: 44×44 logical pixels (WCAG 2.1 AA).
- All widgets must include `Semantics` labels for accessibility.
- iOS native: Swift 5.9, `@MainActor` for UI-thread safety.
- Android native: Kotlin, JVM 17, coroutines for async channel calls.
