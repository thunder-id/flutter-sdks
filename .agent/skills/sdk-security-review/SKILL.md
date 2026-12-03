---
name: sdk-security-review
description: Review the changes since the last release of the ThunderID Flutter SDK for security problems before releasing. Use before cutting a release, when asked for a security review of a branch or pull request, or after a large change to sign-in, tokens, storage, networking or admin components.
---

# SDK Security Review

A focused review of what changed, small enough to run before every release.

## 1. Scope

1. Find the last release tag. Tags look like `vX.Y.Z` (for example `v1.11.0`).
2. List what changed: `git diff --stat <tag>..HEAD`. For a pull request, use its diff instead.
3. Read in full every changed file that handles sign-in, callbacks, tokens, sessions, storage,
   networking, URLs, logging, server-driven rendering or admin actions. Skim the rest for those
   concerns.

## 2. Check

Check the diff against the items below, both in `lib/` and in the native plugin code under `android/` and `ios/`.

- **Redirect sign-in:** `state` and `nonce` come from a cryptographic random source and are held with the PKCE verifier. The callback URL is compared with the configured redirect URI and its `state` checked before the verifier is used or cleared. `error` parameters are handled. Callback parsing uses a real URL parser.
- **Tokens:** No user, session or authorisation decision from a JWT that has only been decoded. Signature, `iss`, `aud`, `exp` and `nonce` are verified first, including for flow assertions and tokens returned by refresh or exchange.
- **Token storage:** Tokens, device secrets and session handles live only in the platform secure store (Keychain with a `ThisDeviceOnly` accessibility class; Keystore-backed storage on Android), never in UserDefaults, SharedPreferences or plain files. A new session replaces the old one rather than merging, and everything is cleared on sign-out and when the base URL or client ID changes.
- **Credential destinations:** Bearer tokens, session handles, attestation tokens and secrets go only to the configured base URL or an explicit allowlist. Credentialed requests do not follow redirects. Certificate-validation bypasses stay limited to loopback and debug builds.
- **Logging:** No tokens, passwords, OTPs, client secrets or session handles in logs at any level or build type. Models that hold secrets redact them in `description`, `toString()` or equivalents.
- **Server- and deep-link-supplied URLs:** Links, redirect URLs and image URLs from the server, flow content or deep links are restricted to `https` before they are opened or loaded. Sign-in uses the system browser, never an embedded web view.
- **Path and query building:** Path segments equal to `.` or `..` are rejected; query strings are built with the platform URL builder, not interpolation; filter values escape quotes and backslashes.
- **Concurrency:** Token refresh is single-flight: concurrent callers share one refresh, because the server revokes the token family on refresh-token reuse.
- **Admin components:** Mutations act on the record that is loaded and shown; drafts, confirmations, secrets and cached state reset when the record changes or the user signs out. Client secrets are masked and copied with the platform's sensitive-clipboard option.
- **Tests:** Every new or changed security-relevant path has a negative test: a forged callback, a wrong `state`, a hostile URL, a redirect, a missing token.

## 3. Report

For each finding give: severity (critical, high, medium, low, info), `file:line`, what is wrong, a
concrete scenario (who the attacker is, what they control, what they gain), confidence, and the fix.
Also list what you checked and found sound, and what you did not read.

**If a finding is exploitable in a released version, stop.** Do not open an issue or a public pull
request, and do not mention it in a commit message or comment. Switch to the `handle-security-report`
skill.
