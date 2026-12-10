// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api/account/organization_units.dart' as account;
import 'api/auth/device_grant_flow.dart';
import 'api/management/management_request.dart';
import 'api/management/management_transport.dart';
import 'api/management/permissions.dart';
import 'api/management/thunderid_management_client.dart';
import 'backend/backend_client.dart';
import 'backend/backend_http_client.dart';
import 'backend/http_transport.dart';
import 'backend/resolve_backend_endpoints.dart';
import 'channel/thunderid_channel.dart';
import 'models/account/organization_unit.dart';
import 'models/attribute_verification.dart';
import 'models/backend.dart';
import 'models/ciba.dart';
import 'models/device_authorization.dart';
import 'models/flow_models.dart';
import 'models/http_request.dart';
import 'models/managed_session.dart';
import 'models/management/agent.dart';
import 'models/management/json_reader.dart';
import 'models/management/management_page.dart';
import 'models/organization_unit_switch.dart';
import 'models/passkey.dart';
import 'models/personal_agent.dart';
import 'models/sign_in_options.dart';
import 'models/sign_out_options.dart';
import 'models/thunderid_config.dart';
import 'models/thunderid_error.dart';
import 'models/token_exchange_config.dart';
import 'models/token_response.dart';
import 'models/user.dart';
import 'models/user_profile.dart';
import 'telemetry/client_telemetry.dart';
import 'telemetry/telemetry.dart';
import 'telemetry/telemetry_rules.dart';

/// Flutter SDK client — Core Lib layer, delegates all protocol operations to
/// the native iOS and Android Platform SDKs via [ThunderIDChannel] (spec §7.1).
///
/// When [ThunderIDConfig.endpoints] sets a backend, sign-in runs on that backend instead, and the
/// native SDKs are used only for the system browser session and the secure store.
class ThunderIDClient {
  final ThunderIDChannel _channel;
  final HttpTransport _httpTransport;
  final HttpTransport? _injectedTransport;
  final DateTime Function() _now;
  bool _initialized = false;
  bool _isLoading = false;

  /// Whether the native SDK was given a base URL, at `initialize` or a later `reInitialize`.
  bool _hasBaseUrl = false;
  String? _afterSignOutUrl;
  ThunderIDConfig? _config;
  ThunderIDManagementClient? _management;
  ClientTelemetry? _telemetry;

  BackendClient? _backend;
  BackendHttpClient? _backendHttp;
  void Function()? _stopBackendWatch;
  final List<void Function()> _signOutListeners = [];
  int _sessionsEnded = 0;

  /// How many sessions have ended on this client, through [signOut] or as [onSignOut] reports. Two
  /// reads that see the same user but a different count belong to different sessions, such as a
  /// sign-out and a sign-in back as the same user.
  int get sessionsEnded => _sessionsEnded;

  /// [httpTransport] and [clock] replace the HTTP transport and the clock used when sign-in runs
  /// on a backend. They exist for tests.
  ThunderIDClient({
    ThunderIDChannel? channel,
    HttpTransport? httpTransport,
    DateTime Function()? clock,
  })  : _channel = channel ?? ThunderIDChannel(),
        _httpTransport = httpTransport ?? ioHttpTransport,
        _injectedTransport = httpTransport,
        _now = clock ?? DateTime.now;

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Initializes the SDK. Must be called once before any other method (spec §5.1).
  Future<bool> initialize(ThunderIDConfig config) async {
    if (_initialized) {
      throw const IAMException(ThunderIDErrorCode.alreadyInitialized, 'SDK is already initialized');
    }
    // Validated before anything else, so a malformed backend fails before any network call.
    final backendEndpoints = resolveBackendEndpoints(config);
    if (backendEndpoints != null) {
      _initializeBackend(backendEndpoints, config);
      return true;
    }
    _requireServerLocation(config);
    final result = await _channel.invoke<bool>('initialize', config.toMap());
    _initialized = result ?? false;
    if (_initialized) {
      _config = config;
      _hasBaseUrl = config.hasBaseUrl;
      _startTelemetry(config);
    }
    return _initialized;
  }

  Future<bool> reInitialize({String? baseUrl, String? clientId}) async {
    _requireInitialized();
    _refuseOnBackend('reInitialize');
    final result = await _channel.invoke<bool>('reInitialize', {
      if (baseUrl != null) 'baseUrl': baseUrl,
      if (clientId != null) 'clientId': clientId,
    });
    if ((result ?? false) && baseUrl != null && baseUrl.trim().isNotEmpty) _hasBaseUrl = true;
    return result ?? false;
  }

  // ── Authentication ────────────────────────────────────────────────────────

  /// App-native sign-in via Flow Execution API (spec §6.1).
  Future<EmbeddedFlowResponse> signIn({
    required EmbeddedSignInPayload payload,
    required EmbeddedFlowRequestConfig request,
    String? sessionId,
  }) async {
    _requireInitialized();
    _refuseOnBackend('The embedded sign-in flow');
    _requireBaseUrl('The embedded sign-in flow');
    final requestMap = request.toMap();
    final ouId = request.organizationUnitId;
    if (ouId != null) {
      // The unit bounds the flow from its first request; a continuation never carries it.
      if (payload.flowId != null) {
        requestMap.remove('ouId');
      } else {
        _requireOrganizationUnitId('signIn', ouId);
        if (request.flowType != FlowType.authentication) {
          throw const IAMException(
            ThunderIDErrorCode.invalidInput,
            'signIn: organizationUnitId bounds an AUTHENTICATION flow only.',
          );
        }
      }
    }
    _isLoading = true;
    try {
      final Map<dynamic, dynamic> result;
      try {
        result = await _channel.invokeMap('signIn', {
          'payload': payload.toMap(),
          'request': requestMap,
          if (sessionId != null) 'sessionId': sessionId,
        });
      } on IAMException catch (error) {
        _telemetry?.telemetry.auth(TelemetryAuthAction.signInFailed, {'error_code': error.code.value});
        rethrow;
      }
      final response = EmbeddedFlowResponse.fromMap(result);
      if (response.flowStatus == FlowStatus.complete) unawaited(_telemetry?.signedIn());
      if (response.flowStatus == FlowStatus.error) {
        // Only a well-formed error code is reported, never the flow's message.
        final code = (result['error'] as Map?)?['code'];
        _telemetry?.telemetry.auth(TelemetryAuthAction.signInFailed, {
          if (code is String && TelemetryApiRules.isErrorCode(code)) 'error_code': code,
        });
      }
      return response;
    } finally {
      _isLoading = false;
    }
  }

  /// Resumes a TRIGGER action (federated/social login) after the server
  /// responded with `type: "REDIRECTION"` (spec §6.1 embedded flow, federated
  /// sign-in extension). The native layer opens [redirectUrl] in a system
  /// browser (Custom Tabs on Android, `ASWebAuthenticationSession` on iOS),
  /// waits for the provider to redirect back to the app's registered
  /// callback scheme, extracts the `code` query parameter, and resubmits the
  /// same flow with `inputs: {"code": code}` — mirroring the exact resubmit
  /// pattern used by the native Android/iOS SDKs.
  ///
  /// Throws [IAMException] with [ThunderIDErrorCode.federatedAuthCancelled]
  /// if the user dismisses the browser without completing sign-in; callers
  /// should treat this as a silent reset rather than an error.
  Future<EmbeddedFlowResponse> continueFederatedAuth({
    required String redirectUrl,
    required String actionId,
    required String applicationId,
    String? flowId,
    String? challengeToken,
  }) async {
    _requireInitialized();
    _refuseOnBackend('continueFederatedAuth');
    _requireBaseUrl('continueFederatedAuth');
    _isLoading = true;
    try {
      final result = await _channel.invokeMap('continueFederatedAuth', {
        'redirectUrl': redirectUrl,
        'actionId': actionId,
        'applicationId': applicationId,
        if (flowId != null) 'flowId': flowId,
        if (challengeToken != null) 'challengeToken': challengeToken,
      });
      return EmbeddedFlowResponse.fromMap(result);
    } finally {
      _isLoading = false;
    }
  }

  /// Performs a native WebAuthn assertion ceremony (sign-in with an existing passkey) after
  /// the server responded with a `passkeyChallenge` in `data.additionalData`, and returns the
  /// flat `credentialId`/`clientDataJSON`/`authenticatorData`/`signature`/`userHandle` input map
  /// to resubmit via [signIn].
  Future<Map<String, String>> performPasskeyAuthentication({required String requestOptionsJson}) async {
    _requireInitialized();
    _refuseOnBackend('performPasskeyAuthentication');
    return _runPasskeyCeremony('performPasskeyAuthentication', {'requestOptionsJson': requestOptionsJson});
  }

  /// Performs a native WebAuthn attestation ceremony (registers a new passkey) after the server
  /// responded with `passkeyCreationOptions` in `data.additionalData`, and returns the flat
  /// `credentialId`/`clientDataJSON`/`attestationObject` input map to resubmit via [signIn].
  Future<Map<String, String>> performPasskeyRegistration({required String creationOptionsJson}) async {
    _requireInitialized();
    _refuseOnBackend('performPasskeyRegistration');
    return _runPasskeyCeremony('performPasskeyRegistration', {'creationOptionsJson': creationOptionsJson});
  }

  /// Whether a passkey prompt is open on the device.
  bool _passkeyCeremonyActive = false;

  /// Runs one passkey ceremony on the device. The native side holds one prompt at a time (on iOS a
  /// second one would replace the first, which then never settles), so a ceremony started while
  /// another is open is refused with [ThunderIDErrorCode.passkeyFailed] and the open one runs on.
  Future<Map<String, String>> _runPasskeyCeremony(String method, Map<String, Object?> args) async {
    if (_passkeyCeremonyActive) {
      throw const IAMException(ThunderIDErrorCode.passkeyFailed, 'Another passkey prompt is already open');
    }
    _passkeyCeremonyActive = true;
    try {
      final result = await _channel.invokeMap(method, args);
      return result.cast<String, String>();
    } finally {
      _passkeyCeremonyActive = false;
    }
  }

  /// Builds the redirect-based sign-in URL. Open this in an in-app browser or
  /// custom tab, then call [handleRedirectCallback] with the callback URL.
  ///
  /// When sign-in runs on a backend, this is the backend's sign-in URL, bound to a fresh PKCE
  /// pair; of [options], only [SignInOptions.organizationUnitId] applies to it, as the `ouId`
  /// query parameter. [signInWithRedirect] opens it and completes sign-in.
  ///
  /// [SignInOptions.organizationUnitId] bounds the sign-in to that organization unit.
  Future<String> buildSignInUrl({SignInOptions? options}) async {
    _requireInitialized();
    final ouId = options?.organizationUnitId;
    if (ouId != null) _requireOrganizationUnitId('signIn', ouId);
    final backend = _backend;
    if (backend != null) return backend.buildSignInUrl(organizationUnitId: ouId);
    final result = await _channel.invoke<String>('buildSignInUrl', {
      if (options != null) 'options': options.toMap(),
    });
    return result ?? '';
  }

  /// Handles the callback URL after a redirect-based sign-in (spec §6.1).
  ///
  /// When sign-in runs on a backend, the callback carries a one-time `session_code`, which is
  /// exchanged with the PKCE verifier of the sign-in [buildSignInUrl] started.
  Future<User> handleRedirectCallback(String url) async {
    _requireInitialized();
    _isLoading = true;
    try {
      final User user;
      try {
        final backend = _backend;
        user = backend != null
            ? await backend.handleRedirectCallback(url)
            : User.fromMap(await _channel.invokeMap('handleRedirectCallback', {'url': url}));
      } on IAMException catch (error) {
        _telemetry?.telemetry.auth(TelemetryAuthAction.signInFailed, {'error_code': error.code.value});
        rethrow;
      }
      unawaited(_telemetry?.signedIn(user));
      return user;
    } finally {
      _isLoading = false;
    }
  }

  /// Opens [buildSignInUrl] in a system browser session (`ASWebAuthenticationSession` on iOS, a
  /// Custom Tab on Android), waits for the redirect back to the app's registered scheme, and
  /// completes sign-in with [handleRedirectCallback].
  ///
  /// Throws [IAMException] with [ThunderIDErrorCode.federatedAuthCancelled] when the user closes
  /// the browser without signing in.
  Future<User> signInWithRedirect({SignInOptions? options}) async {
    _requireInitialized();
    final url = await buildSignInUrl(options: options);
    return handleRedirectCallback(await _openAuthSession(url));
  }

  // ── Organization units ────────────────────────────────────────────────────

  /// Signs in again bounded to the organization unit [ouId], reusing the server's SSO session where
  /// the user can sign in there. The first way that applies is used:
  ///
  /// 1. When sign-in runs on a backend, the backend's `ouSwitch` endpoint switches the session it
  ///    holds, with no browser, and the session is read again. When the backend needs the user
  ///    (`interaction_required`, `login_required`, `consent_required`,
  ///    `account_selection_required`, or a `401`), a sign-in to the unit through the backend opens
  ///    in a system browser session instead, unless [SwitchOrganizationUnitOptions.useBrowser] is
  ///    `false`.
  /// 2. Otherwise the native SDK switches: with a device secret from a `device_sso` sign-in, it is
  ///    exchanged at `{baseUrl}/ou/{ouId}/oauth2/token`, with no browser; then, as
  ///    [SwitchOrganizationUnitOptions.useBrowser] says, a redirect sign-in bounded to the unit or
  ///    the application's `AUTHENTICATION` flow in app-native mode, which returns
  ///    [OrganizationUnitSwitchSignInRequired] when the flow needs the user.
  ///
  /// On success the session belongs to the unit and the user is read again. On failure the previous
  /// session stays as it was, except that a backend reporting `login_required` has ended it. An
  /// unknown unit and a unit the application cannot be used from both fail with
  /// [ThunderIDErrorCode.organizationUnitUnavailable].
  ///
  /// ```dart
  /// final result = await client.switchOrganizationUnit('ou-123');
  /// if (result is OrganizationUnitSwitched) print(result.user.sub);
  /// ```
  Future<OrganizationUnitSwitchResult> switchOrganizationUnit(
    String ouId, {
    SwitchOrganizationUnitOptions options = const SwitchOrganizationUnitOptions(),
  }) async {
    _requireInitialized();
    if (ouId.trim().isEmpty) {
      throw const IAMException(ThunderIDErrorCode.invalidInput, 'ouId must not be empty');
    }
    final backend = _backend;
    if (backend != null) return OrganizationUnitSwitched(await _switchOnBackend(backend, ouId, options));

    final applicationId = options.applicationId;
    final result = await _channel.invokeMap('switchOrganizationUnit', {
      'ouId': ouId,
      'useBrowser': options.useBrowser ?? (applicationId ?? _config?.applicationId) == null,
      if (applicationId != null) 'applicationId': applicationId,
    });
    return OrganizationUnitSwitchResult.fromMap(result.cast<String, dynamic>());
  }

  /// Signs out. When sign-in runs on a backend, the backend ends the session, the session handle
  /// and the stored access token are removed, and the returned URL is the one that ends the session
  /// at the authorization server, falling back to [ThunderIDConfig.afterSignOutUrl].
  Future<String> signOut({SignOutOptions? options, String? sessionId}) async {
    _requireInitialized();
    _isLoading = true;
    try {
      // Reported, and sent, before the session and its token are gone.
      await _telemetry?.signedOut();
      final backend = _backend;
      if (backend != null) {
        final url = await backend.signOut() ?? _afterSignOutUrl ?? '/';
        _sessionsEnded++;
        return url;
      }
      final result = await _channel.invoke<String>('signOut', {
        if (options != null) 'options': options.toMap(),
        if (sessionId != null) 'sessionId': sessionId,
      });
      _sessionsEnded++;
      return result ?? '/';
    } finally {
      _isLoading = false;
    }
  }

  Future<bool> isSignedIn({String? sessionId}) async {
    _requireInitialized();
    final backend = _backend;
    if (backend != null) return (await backend.getSession()).isSignedIn;
    final result = await _channel.invoke<bool>('isSignedIn', {
      if (sessionId != null) 'sessionId': sessionId,
    });
    return result ?? false;
  }

  /// Synchronous — reflects whether the SDK is mid-initialization or mid-token-refresh (spec §7.1).
  ///
  /// When sign-in runs on a backend, it stays true until the first session read settles, so a
  /// route guard does not start a sign-in before it is known whether the user is signed in.
  bool isLoading() => _isLoading || (_backend?.isLoading() ?? false);

  /// Whether sign-in runs on the app's backend, which holds the tokens so the app never does.
  bool isBackendMode() => _backend != null;

  /// Calls [listener] when a signed-in session ends without the app signing out: the backend
  /// reports `login_required`, or a session check finds it gone. A sign-out the app starts itself
  /// does not call it.
  ///
  /// Returns a function that removes the listener.
  void Function() onSignOut(void Function() listener) {
    _signOutListeners.add(listener);
    return () => _signOutListeners.remove(listener);
  }

  // ── Organization units ────────────────────────────────────────────────────

  /// The organization units the signed-in user can access, from `GET /users/me/ous`, with the
  /// unit the list is relative to in [AccessibleOrganizationUnitList.current].
  ///
  /// [scope] narrows the list ([AccessibleOrganizationUnitScope.siblings]: the current unit and the
  /// accessible units that share its parent); [limit] and [offset] page it. Uses the same transport
  /// as [management], so [ThunderIDConfig.http]'s fetcher applies.
  Future<AccessibleOrganizationUnitList> getAccessibleOrganizationUnits({
    AccessibleOrganizationUnitScope? scope,
    int? limit,
    int? offset,
  }) async {
    _requireInitialized();
    _refuseOnBackend('getAccessibleOrganizationUnits');
    final client = management;
    return account.getAccessibleOrganizationUnits(
      baseUrl: _serverBaseUrl('getAccessibleOrganizationUnits', client.baseUrl),
      fetcher: client.fetcher,
      scope: scope,
      limit: limit,
      offset: offset,
    );
  }

  /// The organization unit the signed-in session was issued for, from its `ouId`, `ouHandle` and
  /// `ouName` claims, or `null` when no one is signed in or the claims are absent.
  ///
  /// For display only: never base an authorization decision on it.
  Future<CurrentOrganizationUnit?> getCurrentOrganizationUnit() async {
    _requireInitialized();
    if (!await isSignedIn()) return null;
    return CurrentOrganizationUnit.fromClaims((await getUser()).claims);
  }

  // ── Backchannel and device authorization ──────────────────────────────────

  /// Starts a Client-Initiated Backchannel Authentication request (CIBA, poll mode) at the
  /// `backchannel_authentication_endpoint` the server's discovery metadata names, and returns the
  /// `authReqId` with its lifetime and polling interval. Poll it with [pollCIBA].
  ///
  /// The SDK holds no client secret, so this works only for an application registered as a public
  /// client (`token_endpoint_auth_method: none`); a confidential registration is unsupported and
  /// the server refuses it. A server whose metadata has no backchannel endpoint raises
  /// [ThunderIDErrorCode.operationNotSupported], as does a native SDK without CIBA.
  Future<CIBAInitiateResponse> initiateCIBA(CIBAInitiateOptions options) async {
    _requireInitialized();
    _refuseOnBackend('initiateCIBA');
    options.validate();
    return CIBAInitiateResponse.fromMap(await _invokeNativeOperation('initiateCIBA', {'options': options.toMap()}));
  }

  /// Polls the token endpoint with the `urn:openid:params:grant-type:ciba` grant for [authReqId],
  /// no more often than every [interval] seconds and slowing down on `slow_down`, until the user
  /// approves, denies or the request expires after [expiresIn] seconds. On approval the tokens are
  /// stored as a sign-in stores them, and returned.
  ///
  /// A denial or an expiry raises [IAMException] with the server's `error` in its message.
  Future<TokenResponse> pollCIBA(String authReqId, int interval, {int? expiresIn}) async {
    _requireInitialized();
    _refuseOnBackend('pollCIBA');
    if (authReqId.trim().isEmpty) {
      throw const IAMException(ThunderIDErrorCode.invalidInput, 'pollCIBA: an authReqId is required.');
    }
    return TokenResponse.fromMap(
      await _invokeNativeOperation('pollCIBA', {
        'authReqId': authReqId,
        'interval': interval < 1 ? 1 : interval,
        if (expiresIn != null) 'expiresIn': expiresIn,
      }),
    );
  }

  /// Starts a device authorization request (RFC 8628) at `/oauth2/device-authorize`, for an
  /// input-constrained device such as a TV. Show the returned user code and verification URI, and
  /// poll with [pollDeviceAuthorization]. [scopes] defaults to [ThunderIDConfig.scopes].
  ///
  /// The device code it returns is a credential: never show or log it.
  Future<DeviceAuthorization> startDeviceAuthorization({List<String>? scopes}) async {
    _requireInitialized();
    _refuseOnBackend('startDeviceAuthorization');
    return DeviceAuthorization.fromMap(
      await _invokeNativeOperation('startDeviceAuthorization', {if (scopes != null) 'scopes': scopes}),
    );
  }

  /// Polls the token endpoint with the `urn:ietf:params:oauth:grant-type:device_code` grant for
  /// [authorization], under the same rules as [pollCIBA], and stores the tokens on success.
  Future<TokenResponse> pollDeviceAuthorization(DeviceAuthorization authorization) async {
    _requireInitialized();
    _refuseOnBackend('pollDeviceAuthorization');
    return TokenResponse.fromMap(
      await _invokeNativeOperation('pollDeviceAuthorization', {
        'deviceCode': authorization.deviceCode,
        'interval': authorization.interval < 1 ? 1 : authorization.interval,
        'expiresIn': authorization.expiresIn,
      }),
    );
  }

  /// Runs one step of the server's `DEVICE_GRANT` flow, so the user approves a device by the code
  /// it shows. Driven like any embedded flow.
  ///
  /// The first call starts the flow for [applicationId] (defaulting to
  /// [ThunderIDConfig.applicationId]) with [userCode] when the user has typed it. Later calls pass
  /// the previous response's `flowId` as [flowId], with the step's [actionId], [inputs] and
  /// [challengeToken]. When the flow ends, the device is told the outcome; a refused flow comes
  /// back as a [FlowStatus.error] response.
  Future<EmbeddedFlowResponse> verifyDeviceCode({
    String? userCode,
    String? applicationId,
    String? flowId,
    String? actionId,
    Map<String, String> inputs = const {},
    String? challengeToken,
  }) async {
    _requireInitialized();
    _refuseOnBackend('verifyDeviceCode');
    final config = _config!;
    return executeDeviceGrantFlow(
      baseUrl: _serverBaseUrl('verifyDeviceCode', config.baseUrl),
      fetcher: _flowFetcher(config),
      applicationId: applicationId ?? config.applicationId,
      userCode: userCode,
      executionId: flowId,
      actionId: actionId,
      inputs: inputs,
      challengeToken: challengeToken,
    );
  }

  // ── Registration ──────────────────────────────────────────────────────────

  Future<EmbeddedFlowResponse> signUp({
    EmbeddedSignInPayload? payload,
    EmbeddedFlowRequestConfig? request,
  }) async {
    _requireInitialized();
    _refuseOnBackend('signUp');
    _requireBaseUrl('signUp');
    final result = await _channel.invokeMap('signUp', {
      if (payload != null) 'payload': payload.toMap(),
      if (request != null) 'request': request.toMap(),
    });
    return EmbeddedFlowResponse.fromMap(result);
  }

  // ── Token & Session ───────────────────────────────────────────────────────

  /// Returns a valid access token.
  ///
  /// When sign-in runs on a backend, this is the token for requests under
  /// `endpoints.backend.bypass`, from the backend's token endpoint: it carries no refresh token and
  /// is requested again shortly before it expires.
  Future<String> getAccessToken({String? sessionId}) async {
    _requireInitialized();
    final backend = _backend;
    if (backend != null) return backend.getAccessToken();
    final result = await _channel.invoke<String>('getAccessToken', {
      if (sessionId != null) 'sessionId': sessionId,
    });
    return result ?? '';
  }

  Future<Map<String, dynamic>> decodeJwtToken(String token) async {
    _requireInitialized();
    final result = await _channel.invokeMap('decodeJwtToken', {'token': token});
    return result.cast<String, dynamic>();
  }

  Future<TokenResponse> exchangeToken(TokenExchangeRequestConfig config, {String? sessionId}) async {
    _requireInitialized();
    _refuseOnBackend('exchangeToken');
    final result = await _channel.invokeMap('exchangeToken', {
      'config': config.toMap(),
      if (sessionId != null) 'sessionId': sessionId,
    });
    return TokenResponse.fromMap(result);
  }

  void clearSession({String? sessionId}) {
    if (!_initialized) return;
    final backend = _backend;
    if (backend != null) {
      unawaited(backend.clearLocalSession());
      return;
    }
    _channel.invoke<void>('clearSession', {
      if (sessionId != null) 'sessionId': sessionId,
    });
  }

  // ── User & Profile ────────────────────────────────────────────────────────

  /// Returns the signed-in user. When sign-in runs on a backend, these are the ID token's user
  /// claims as the backend's session reports them.
  Future<User> getUser({Map<String, dynamic>? options}) async {
    _requireInitialized();
    final backend = _backend;
    if (backend != null) {
      return User((await backend.getSession()).user ?? const {});
    }
    final result = await _channel.invokeMap('getUser', options);
    return User.fromMap(result);
  }

  /// Overrides the user cached by the native SDK.
  ///
  /// [getUser] returns that cache when it is populated, so a merge of freshly
  /// fetched `/users/me` attributes has to be written back through here, or the
  /// next [getUser] would hand back the pre-merge claims.
  Future<void> setCachedUser(User user) async {
    _requireInitialized();
    _refuseOnBackend('setCachedUser');
    await _channel.invoke<void>('setCachedUser', {'user': user.toMap()});
  }

  /// The signed-in user's full profile, from `GET /users/me`.
  Future<UserProfile> getUserProfile({Map<String, dynamic>? options}) async {
    _requireInitialized();
    _refuseOnBackend('getUserProfile');
    _requireBaseUrl('getUserProfile');
    final result = await _channel.invokeMap('getUserProfile', options);
    return UserProfile.fromMap(result);
  }

  /// Attribute schema describing which profile fields exist and how they validate,
  /// from `GET /users/me/meta`.
  Future<Map<String, AttributeSchema>> getUserSchema() async {
    _requireInitialized();
    _refuseOnBackend('getUserSchema');
    _requireBaseUrl('getUserSchema');
    final result = await _channel.invokeMap('getUserSchema');
    return {
      for (final entry in result.entries) entry.key.toString(): AttributeSchema.fromMap(entry.value as Map),
    };
  }

  /// The signed-in user's `GET /users/me/meta`: the attribute schema and the self-service flows the
  /// server names, such as the attribute verification flow.
  Future<UsersMeMetaResponse> getUserMeta() async {
    _requireInitialized();
    _refuseOnBackend('getUserMeta');
    _requireBaseUrl('getUserMeta');
    return UsersMeMetaResponse.fromMap(await _channel.invokeMap('getUserMeta'));
  }

  /// Saves [payload] as the signed-in user's attributes via `PUT /users/me`.
  ///
  /// The server replaces the whole attribute set, so [payload] must carry every
  /// attribute the profile should keep, not just the edited one.
  Future<UserProfile> updateUserProfile(Map<String, dynamic> payload) async {
    _requireInitialized();
    _refuseOnBackend('updateUserProfile');
    _requireBaseUrl('updateUserProfile');
    final result = await _channel.invokeMap('updateUserProfile', {
      'payload': payload,
    });
    return UserProfile.fromMap(result);
  }

  /// Changes one of the signed-in user's own credentials via
  /// `POST /users/me/update-credentials`.
  ///
  /// The self-service write path does not verify the account's existing value today, so this
  /// call collects only the new value, matching the Android/iOS/React/Vue SDKs.
  Future<void> updateUserCredentials({
    String attribute = 'password',
    required String newValue,
  }) async {
    _requireInitialized();
    _refuseOnBackend('updateUserCredentials');
    _requireBaseUrl('updateUserCredentials');
    await _channel.invoke<void>('updateUserCredentials', {
      'attribute': attribute,
      'newValue': newValue,
    });
  }

  // ── Self user attribute verification ────────────────────────────────────

  /// Runs one step of self user attribute verification, a `SELF` flow the native SDK sends
  /// with the signed-in user's access token, from which the server takes the user.
  ///
  /// Without [payload], starts verifying [attribute], such as `email`, with the flow named by
  /// [handle]; the flow sends a code or a link to the attribute's stored value. With [payload],
  /// continues that execution: [EmbeddedSignInPayload.flowId] is the step's execution ID, and a
  /// resend submits its action with no inputs. `COMPLETE` means the server recorded the
  /// verification, so read [UserProfile.verifiedAttributes] again to see it.
  ///
  /// The request goes to `{baseUrl}/flow/execute`. The native SDK refuses, before any request and
  /// with [ThunderIDErrorCode.invalidInput], a start without a handle or attribute and a
  /// continuation without an execution ID. A refusal from the server, an `ERROR` step or an HTTP
  /// 4xx, is [ThunderIDErrorCode.verificationFailed], without the response body.
  Future<EmbeddedFlowResponse> verifyAttribute({
    String? attribute,
    String handle = AttributeVerification.defaultFlowHandle,
    EmbeddedSignInPayload? payload,
  }) async {
    _requireInitialized();
    _refuseOnBackend('verifyAttribute');
    _requireBaseUrl('verifyAttribute');
    final result = await _channel.invokeMap('verifyAttribute', {
      if (payload != null)
        'payload': payload.toMap()
      else ...{
        'attribute': attribute ?? '',
        'handle': handle,
      },
    });
    return EmbeddedFlowResponse.fromMap(result);
  }

  // ── Personal agents ─────────────────────────────────────────────────────

  // The `/users/me/agents` calls are the signed-in user's own requests, so the native SDK sends
  // them with the user's token, like the other `/users/me` calls, never through a management
  // fetcher. It refuses a blank agent ID with [ThunderIDErrorCode.invalidInput] before any request,
  // and maps a 403 to [ThunderIDErrorCode.forbidden] and a 404 to [ThunderIDErrorCode.notFound].

  /// The agents the signed-in user owns in the organization unit their token names, from
  /// `GET /users/me/agents`. [kind], one of [AgentKind], lists only the agents of that kind.
  Future<ManagementPage<Agent>> getMeAgents({String? kind, int? limit, int? offset}) async {
    _requireInitialized();
    _refuseOnBackend('getMeAgents');
    _requireBaseUrl('getMeAgents');
    final result = await _channel.invokeMap('getMeAgents', {
      if (kind != null) 'kind': kind,
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
    });
    return ManagementPage.fromJson(result, 'agents', (item) => Agent.fromJson(readMap(item)));
  }

  /// One of the signed-in user's agents, from `GET /users/me/agents/{id}`.
  Future<Agent> getMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('getMeAgent');
    _requireBaseUrl('getMeAgent');
    return Agent.fromJson(readMap(await _channel.invokeMap('getMeAgent', {'id': id})));
  }

  /// Replaces the part of one of the signed-in user's personal agents its owner may change, through
  /// `PUT /users/me/agents/{id}`. [PersonalAgentFormValues.updateRequest] builds [request].
  Future<Agent> updateMeAgent(String id, UpdateMeAgentRequest request) async {
    _requireInitialized();
    _refuseOnBackend('updateMeAgent');
    _requireBaseUrl('updateMeAgent');
    final result = await _channel.invokeMap('updateMeAgent', {'id': id, 'request': request.toJson()});
    return Agent.fromJson(readMap(result));
  }

  /// Deletes one of the signed-in user's personal agents, through `DELETE /users/me/agents/{id}`.
  Future<void> deleteMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('deleteMeAgent');
    _requireBaseUrl('deleteMeAgent');
    await _channel.invoke<void>('deleteMeAgent', {'id': id});
  }

  /// Places the signed-in user's own suspension on one of their agents. Any other suspension, such
  /// as the organization's, is unaffected.
  Future<void> suspendMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('suspendMeAgent');
    _requireBaseUrl('suspendMeAgent');
    await _channel.invoke<void>('suspendMeAgent', {'id': id});
  }

  /// Lifts the signed-in user's own suspension of one of their agents, leaving any other suspension
  /// in force. [MeAgentSuspensionAction.available] tells whether the user holds one.
  Future<void> unsuspendMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('unsuspendMeAgent');
    _requireBaseUrl('unsuspendMeAgent');
    await _channel.invoke<void>('unsuspendMeAgent', {'id': id});
  }

  /// Places the signed-in user's own suspension on every agent they own, at once.
  Future<SuspendAllMeAgentsResponse> suspendAllMeAgents() async {
    _requireInitialized();
    _refuseOnBackend('suspendAllMeAgents');
    _requireBaseUrl('suspendAllMeAgents');
    return SuspendAllMeAgentsResponse.fromJson(readMap(await _channel.invokeMap('suspendAllMeAgents')));
  }

  // ── Active sessions ─────────────────────────────────────────────────────

  // The `/users/me/sessions` calls are the signed-in user's own requests, so the native SDK sends
  // them with the user's token, like the other `/users/me` calls, and encodes the session ID as a
  // path segment. It refuses a blank session ID with [ThunderIDErrorCode.invalidInput] before any
  // request, and maps a 403 to [ThunderIDErrorCode.forbidden].

  /// A page of the signed-in user's live sessions, most recently active first, from
  /// `GET /users/me/sessions`. The session that issued the access token has
  /// [ManagedSession.isCurrent] set.
  Future<ManagedSessionListResponse> getMeSessions({int? limit, int? offset}) async {
    _requireInitialized();
    _refuseOnBackend('getMeSessions');
    _requireBaseUrl('getMeSessions');
    final result = await _channel.invokeMap('getMeSessions', {
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
    });
    return ManagedSessionListResponse.fromJson(readMap(result));
  }

  /// Revokes one of the signed-in user's sessions, signing it out, through
  /// `DELETE /users/me/sessions/{id}`. A session the user doesn't have is left as it is, and the
  /// response then holds no sessions.
  Future<ManagedSessionRevocationResponse> revokeMeSession(String sessionId) async {
    _requireInitialized();
    _refuseOnBackend('revokeMeSession');
    _requireBaseUrl('revokeMeSession');
    final result = await _channel.invokeMap('revokeMeSession', {'sessionId': sessionId});
    return ManagedSessionRevocationResponse.fromJson(readMap(result));
  }

  /// Revokes the signed-in user's sessions, through `DELETE /users/me/sessions`. With
  /// [excludeCurrent] the session that issued the access token is kept, so the user stays signed
  /// in; the server refuses that when the token identifies no session. Without it, the current
  /// session is revoked too, which ends the token this call was made with.
  Future<ManagedSessionRevocationResponse> revokeMeSessions({bool excludeCurrent = false}) async {
    _requireInitialized();
    _refuseOnBackend('revokeMeSessions');
    _requireBaseUrl('revokeMeSessions');
    final result = await _channel.invokeMap('revokeMeSessions', {'excludeCurrent': excludeCurrent});
    return ManagedSessionRevocationResponse.fromJson(readMap(result));
  }

  // ── Passkeys ────────────────────────────────────────────────────────────

  // The `/users/me/passkeys` calls are the signed-in user's own requests, so the native SDK sends
  // them with the user's token, like the other `/users/me` calls, and encodes the passkey ID as a
  // path segment. It refuses a blank passkey ID with [ThunderIDErrorCode.invalidInput] before any
  // request (and this client refuses `.` and `..`), and maps a 403 to [ThunderIDErrorCode.forbidden] and a 404 to
  // [ThunderIDErrorCode.notFound]. A refusal with one of the server's passkey codes carries the
  // code, which `resolvePasskeyErrorKey` turns into a message.

  /// The signed-in user's passkeys, from `GET /users/me/passkeys`. The list is not paged.
  Future<PasskeyListResponse> getMePasskeys() async {
    _requireInitialized();
    _refuseOnBackend('getMePasskeys');
    _requireBaseUrl('getMePasskeys');
    return PasskeyListResponse.fromJson(readMap(await _channel.invokeMap('getMePasskeys')));
  }

  /// Starts adding a passkey for the signed-in user, at `POST /users/me/passkeys/register/start`, and
  /// returns the WebAuthn creation options for the device and the session token to finish with.
  ///
  /// [relyingPartyId] is the relying party to create the passkey for. When omitted, the server uses
  /// the passkey relying party ID of the application the token was issued to, which is what an app
  /// wants unless it serves more than one relying party.
  Future<PasskeyRegistrationStartResponse> startMePasskeyRegistration({String? relyingPartyId}) async {
    _requireInitialized();
    _refuseOnBackend('startMePasskeyRegistration');
    _requireBaseUrl('startMePasskeyRegistration');
    final result = await _channel.invokeMap('startMePasskeyRegistration', {
      if (relyingPartyId != null) 'relyingPartyId': relyingPartyId,
    });
    final start = PasskeyRegistrationStartResponse.fromJson(readMap(result));
    // Without a session token the registration can never be finished, so the device must not be
    // asked to create a passkey for it.
    if (start.sessionToken.isEmpty) {
      throw const IAMException(
        ThunderIDErrorCode.serverError,
        'The server returned no passkey registration session token',
      );
    }
    return start;
  }

  /// Starts adding a passkey and has the device create it: [startMePasskeyRegistration], then the
  /// platform's passkey prompt through [performPasskeyRegistration]. The passkey is not saved until
  /// [finishMePasskeyRegistration] is called with the result.
  ///
  /// [isCurrent], when given, is asked once the registration has started and before the device
  /// prompt opens; when it returns `false`, such as after the user who started it signed out, the
  /// prompt never opens and the call throws [ThunderIDErrorCode.passkeyCancelled].
  ///
  /// Throws [IAMException] with [ThunderIDErrorCode.passkeyCancelled] when the user dismisses the
  /// prompt or it times out, and [ThunderIDErrorCode.passkeyFailed] when the device returns no
  /// usable credential.
  Future<PendingPasskeyRegistration> createMePasskey({String? relyingPartyId, bool Function()? isCurrent}) async {
    final start = await startMePasskeyRegistration(relyingPartyId: relyingPartyId);
    if (isCurrent != null && !isCurrent()) {
      throw const IAMException(ThunderIDErrorCode.passkeyCancelled, 'The passkey registration was discarded');
    }
    final inputs = await performPasskeyRegistration(creationOptionsJson: start.creationOptionsJson);
    final credential = PasskeyRegistrationCredential.fromAttestationInputs(inputs);
    if (credential == null) {
      throw const IAMException(ThunderIDErrorCode.passkeyFailed, 'The device returned no passkey credential');
    }
    return PendingPasskeyRegistration(credential: credential, sessionToken: start.sessionToken);
  }

  /// Saves the passkey the device created for the signed-in user, at
  /// `POST /users/me/passkeys/register/finish`, and returns it. [name], up to [Passkey.nameMaxLength]
  /// characters, lets the user tell their passkeys apart; an empty one saves the passkey without a
  /// name. A registration that fails here cannot be finished again: start over.
  Future<Passkey> finishMePasskeyRegistration(PendingPasskeyRegistration registration, {String? name}) async {
    _requireInitialized();
    _refuseOnBackend('finishMePasskeyRegistration');
    _requireBaseUrl('finishMePasskeyRegistration');
    final result = await _channel.invokeMap('finishMePasskeyRegistration', {
      'sessionToken': registration.sessionToken,
      'credential': registration.credential.toJson(),
      if (name != null && name.isNotEmpty) 'name': name,
    });
    return Passkey.fromJson(readMap(result));
  }

  /// Removes one of the signed-in user's passkeys, through `DELETE /users/me/passkeys/{id}`. The
  /// passkey stays in the user's passkey provider, which can no longer sign in with it.
  Future<void> deleteMePasskey(String passkeyId) async {
    _requireInitialized();
    _refuseOnBackend('deleteMePasskey');
    _requireBaseUrl('deleteMePasskey');
    // `.` and `..` would name another path than the passkey's own, so they never reach the server.
    if (passkeyId == '.' || passkeyId == '..') {
      throw const IAMException(ThunderIDErrorCode.invalidInput, 'passkeyId must not be a dot segment');
    }
    await _channel.invoke<void>('deleteMePasskey', {'passkeyId': passkeyId});
  }

  // ── Flow Meta ─────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getFlowMeta(
    String applicationId, {
    String language = 'en-US',
  }) async {
    _requireInitialized();
    _refuseOnBackend('getFlowMeta');
    _requireBaseUrl('getFlowMeta');
    final result = await _channel.invokeMap('getFlowMeta', {
      'applicationId': applicationId,
      'language': language,
    });
    return result.cast<String, dynamic>();
  }

  /// Stops the session checks that run while sign-in runs on a backend. Call it once the client is
  /// no longer used; [ThunderIDProvider] does so for the client it creates.
  void dispose() {
    _stopBackendWatch?.call();
    _stopBackendWatch = null;
    unawaited(_telemetry?.telemetry.dispose());
  }

  // ── Telemetry ─────────────────────────────────────────────────────────────

  /// Reports an event the app names, for what is neither a screen, an API call the SDK makes nor
  /// a link (spec "Telemetry"). Does nothing unless [ThunderIDConfig.telemetry] is configured.
  ///
  /// [name] is `<type>.<action>`; the configured prefix is added. [data] holds codes only, never a
  /// name or anything a user typed.
  void track(String name, [Map<String, String> data = const {}]) => _telemetry?.telemetry.track(name, data);

  /// Reports a screen view from its route pattern, such as `/applications/:id`, never the
  /// concrete path. [TelemetryNavigatorObserver] calls it on each navigation.
  void trackPageView(String pattern) => _telemetry?.telemetry.page(pattern);

  /// Reports a link that leaves the app, with its host and path only.
  void trackLink(Uri url) => _telemetry?.telemetry.link(url);

  /// Reports [url] as a link that leaves the app, then opens it outside the app.
  Future<bool> openExternalLink(Uri url) {
    trackLink(url);
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }

  /// Sends the telemetry events that are waiting, such as when the app moves to the background.
  Future<void> flushTelemetry() => _telemetry?.telemetry.flush() ?? Future.value();

  // ── HTTP ──────────────────────────────────────────────────────────────────

  /// Sends a request to the app's API when sign-in runs on a backend.
  ///
  /// A path starting with `/`, or a URL under the backend's proxy (`endpoints.backend.proxy`,
  /// resolved against [ThunderIDConfig.baseUrl], the backend), goes through the proxy with the
  /// session handle; the backend attaches the access token. A URL under
  /// one of `endpoints.backend.bypass.urls` goes straight there, with the access token unless
  /// `attachToken` is off. Any other URL is refused with
  /// [ThunderIDErrorCode.backendUnsupportedUrl] and nothing is sent.
  ///
  /// Every status comes back as a response; a `401` that is not the backend's `session_expired`
  /// or `login_required` is the API's own answer and is returned untouched.
  Future<HttpResponseData> httpRequest(HttpRequestConfig request) async {
    _requireInitialized();
    final backendHttp = _backendHttp;
    if (backendHttp == null) {
      throw const IAMException(
        ThunderIDErrorCode.operationNotSupported,
        'httpRequest is only available when sign-in runs on a backend (endpoints.backend)',
      );
    }
    final telemetry = _telemetry;
    if (telemetry == null) return backendHttp.request(request);
    final HttpResponseData response;
    try {
      response = await backendHttp.request(request);
    } catch (_) {
      telemetry.observeHttp(request);
      rethrow;
    }
    telemetry.observeHttp(request, response: response);
    return response;
  }

  // ── Management ────────────────────────────────────────────────────────────

  /// Management operations for users, user types, groups, roles, agents, agent types, and
  /// applications, authorized with the signed-in user's access token (spec "Management
  /// operations").
  ///
  /// Uses [ThunderIDConfig.endpoints] for collection URL overrides and
  /// [ThunderIDConfig.http]'s fetcher, when set, as the transport. Collection URLs are built on
  /// [ThunderIDConfig.baseUrl].
  ///
  /// When sign-in runs on a backend, [ThunderIDConfig.baseUrl] is the backend: collection URLs are
  /// built on its proxy (`endpoints.backend.proxy`), and requests go through the proxy with the
  /// session handle. The backend attaches the access token; none is requested here.
  ThunderIDManagementClient get management {
    _requireInitialized();
    final config = _config!;
    final backendHttp = _backendHttp;
    final fetcher = config.http?.fetcher ??
        (backendHttp != null
            ? _backendManagementFetcher(backendHttp)
            : createAuthenticatedFetcher(getAccessToken, allowInsecureConnections: config.allowInsecureConnections));
    return _management ??= ThunderIDManagementClient(
      baseUrl: _backend?.endpoints.proxy ?? (config.hasBaseUrl ? config.baseUrl : null),
      endpoints: config.endpoints?.collections ?? const {},
      // Every call that does not pass its own fetcher is reported to the telemetry, when it is on.
      fetcher: _telemetry?.observe(fetcher) ?? fetcher,
      accessTokenProvider: getAccessToken,
      allowInsecureConnections: config.allowInsecureConnections,
    );
  }

  /// Sends management requests through the backend's proxy with the session handle, the way
  /// [httpRequest] does. No access token is requested: the backend attaches it.
  static ManagementFetcher _backendManagementFetcher(BackendHttpClient backendHttp) =>
      (ManagementRequest request) async {
        final response = await backendHttp.request(
          HttpRequestConfig(
            url: request.url.toString(),
            method: request.method,
            headers: request.headers,
            data: request.body,
          ),
        );
        return ManagementResponse(statusCode: response.statusCode, body: response.body);
      };

  /// The permissions the signed-in user's access token carries, read from its `scope`/`scopes`
  /// claim. Decoded, not verified: use it only to decide what to show, and test a requirement
  /// against it with [hasPermission].
  ///
  /// When sign-in runs on a backend, they come only from the backend's session (`scope`): the token
  /// stays on the backend, so a session without `scope` grants nothing, and no token is requested.
  Future<List<String>> getGrantedPermissions({String? sessionId}) async {
    final backend = _backend;
    if (backend != null) {
      final scope = (await backend.getSession()).scope;
      return scope == null ? const [] : scope.split(' ').where((entry) => entry.isNotEmpty).toList();
    }
    return getTokenPermissions(await getAccessToken(sessionId: sessionId));
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  void _initializeBackend(ResolvedBackendEndpoints endpoints, ThunderIDConfig config) {
    // The native SDK is not initialized: the backend runs the OAuth flow, so nothing here talks to
    // the ThunderID server or reads its discovery metadata.
    final backend = BackendClient(
      endpoints,
      channel: _channel,
      vendor: config.vendor,
      transport: _httpTransport,
      now: _now,
      onSignedOut: _notifySignedOut,
    );
    _backend = backend;
    _config = config;
    _backendHttp = BackendHttpClient(backend, _httpTransport);
    _afterSignOutUrl = config.afterSignOutUrl;
    // Checks on returning to the foreground run either way; polling only when asked for.
    _stopBackendWatch = backend.watch(config.session.checkInterval);
    _initialized = true;
    _startTelemetry(config);
    // Read the session now, so the client reports loading until it is known whether the user is
    // signed in. A failed read is retried by the next call that needs the session.
    unawaited(backend.getSession().then<void>((_) {}, onError: (Object _) {}));
  }

  void _startTelemetry(ThunderIDConfig config) {
    _telemetry = ClientTelemetry.create(
      config.telemetry,
      baseUrl: config.hasBaseUrl ? config.baseUrl : null,
      backend: _backend != null,
      allowLoopback: config.allowInsecureConnections,
      transport: _httpTransport,
      accessToken: getAccessToken,
      currentUser: () async => await isSignedIn() ? await getUser() : null,
      store: (
        read: (key) => _channel.invoke<String>('readSecureValue', {'vendor': config.vendor, 'key': key}),
        write: (key, value) => value == null
            ? _channel.invoke<void>('deleteSecureValue', {'vendor': config.vendor, 'key': key})
            : _channel.invoke<void>('writeSecureValue', {'vendor': config.vendor, 'key': key, 'value': value}),
      ),
    );
  }

  /// OAuth errors that mean the server needs the user, so a switch on a backend signs in instead.
  static const Set<String> _interactionErrors = {
    'interaction_required',
    'login_required',
    'consent_required',
    'account_selection_required',
  };

  /// Switches at the backend's `ouSwitch` endpoint, then reads the session again. When the backend
  /// needs the user, signs in to the unit through the backend in a system browser session instead.
  Future<User> _switchOnBackend(
    BackendClient backend,
    String ouId,
    SwitchOrganizationUnitOptions options,
  ) async {
    final refusal = await backend.switchOrganizationUnit(ouId);
    if (refusal == null) {
      // The switch is committed at the backend from here on. The session is read again once more
      // if the first read fails; when that fails too the error goes up, and the provider reads the
      // session again rather than keeping the previous unit's user.
      BackendSession session;
      try {
        session = await backend.getSession(reload: true);
      } catch (_) {
        session = await backend.getSession(reload: true);
      }
      if (!session.isSignedIn) {
        // The backend answered the switch but no longer reports a session, so nothing was switched to.
        throw const IAMException(ThunderIDErrorCode.sessionExpired, 'The backend session ended during the switch');
      }
      return User(session.user ?? const {});
    }

    final error = refusal.error;
    if (error != null && _interactionErrors.contains(error) && options.useBrowser != false) {
      final url = await backend.buildSignInUrl(organizationUnitId: ouId);
      return handleRedirectCallback(await _openAuthSession(url));
    }
    throw IAMException(
      error == 'unauthorized_client'
          ? ThunderIDErrorCode.organizationUnitUnavailable
          : ThunderIDErrorCode.authenticationFailed,
      'The backend refused the switch: ${error ?? 'no error'}',
    );
  }

  /// Opens [url] in a system browser session and returns the callback URL it comes back to.
  Future<String> _openAuthSession(String url) async {
    final callbackUrl = await _channel.invoke<String>('openAuthSession', {'url': url});
    if (callbackUrl == null || callbackUrl.isEmpty) {
      throw const IAMException(ThunderIDErrorCode.invalidRedirectUri, 'The browser session returned no callback');
    }
    return callbackUrl;
  }

  void _notifySignedOut() {
    _sessionsEnded++;
    unawaited(_telemetry?.signedOut(expired: true));
    for (final listener in List.of(_signOutListeners)) {
      listener();
    }
  }

  /// The operations that drive an embedded flow, hand out a token, or depend on the native SDK's
  /// session are refused while sign-in runs on a backend: the backend holds the session and the
  /// tokens.
  void _refuseOnBackend(String operation) {
    if (_backend == null) return;
    throw IAMException(
      ThunderIDErrorCode.operationNotSupported,
      '$operation is not available when sign-in runs on a backend',
    );
  }

  /// The native SDK finds the server by `baseUrl`, or reads a standard OpenID Connect provider's
  /// endpoints from `endpoints.wellKnown`. A configuration with neither fails here, before the
  /// native SDK is called and so before any network call.
  static void _requireServerLocation(ThunderIDConfig config) {
    if (config.hasBaseUrl) return;
    final wellKnown = config.endpoints?.wellKnown?.trim() ?? '';
    if (wellKnown.isEmpty) {
      throw const IAMException(
        ThunderIDErrorCode.invalidConfiguration,
        'Either baseUrl or endpoints.wellKnown is required: set baseUrl to the ThunderID server, or '
        'endpoints.wellKnown to the discovery document of an OpenID Connect provider',
      );
    }
    final uri = Uri.tryParse(wellKnown);
    if (uri == null || !isAllowedManagementUrl(uri)) {
      throw const IAMException(
        ThunderIDErrorCode.invalidConfiguration,
        'endpoints.wellKnown must be an HTTPS URL (plain HTTP is accepted for a loopback address only)',
      );
    }
  }

  /// The organization unit id, or [ThunderIDErrorCode.invalidInput] when it is blank.
  String _requireOrganizationUnitId(String operation, String organizationUnitId) {
    if (organizationUnitId.trim().isEmpty) {
      throw IAMException(ThunderIDErrorCode.invalidInput, '$operation: an organization unit id is required.');
    }
    return organizationUnitId;
  }

  /// Calls an operation the native SDK carries out. A native SDK that does not implement it raises
  /// [ThunderIDErrorCode.operationNotSupported] rather than the channel's missing plugin error.
  Future<Map<dynamic, dynamic>> _invokeNativeOperation(String method, Map<String, dynamic> args) async {
    try {
      return await _channel.invokeMap(method, args);
    } on MissingPluginException {
      throw IAMException(
        ThunderIDErrorCode.operationNotSupported,
        '$method is not supported by the native ThunderID SDK on this platform',
      );
    }
  }

  /// Refuses an operation that addresses the ThunderID server by `baseUrl` when the client was
  /// configured with `endpoints.wellKnown` alone. Nothing is sent, and the native SDK is not called.
  void _requireBaseUrl(String operation) {
    if (_backend != null || _hasBaseUrl) return;
    throw IAMException(
      ThunderIDErrorCode.invalidConfiguration,
      '$operation addresses the ThunderID server and needs baseUrl, which is not set: '
      'the client is configured with endpoints.wellKnown only',
    );
  }

  /// The ThunderID server's base URL for a request the Dart layer sends itself, or
  /// [ThunderIDErrorCode.invalidConfiguration] when the client has none.
  String _serverBaseUrl(String operation, String? baseUrl) {
    _requireBaseUrl(operation);
    if (baseUrl != null && baseUrl.trim().isNotEmpty) return baseUrl;
    throw IAMException(
      ThunderIDErrorCode.invalidConfiguration,
      '$operation addresses the ThunderID server and needs baseUrl, which is not set',
    );
  }

  /// The transport for the flow requests the Dart layer sends itself. They carry no access token.
  ManagementFetcher _flowFetcher(ThunderIDConfig config) {
    final transport = _injectedTransport;
    if (transport == null) {
      return createAuthenticatedFetcher(
        () async => '',
        allowInsecureConnections: config.allowInsecureConnections,
      );
    }
    return (request) async {
      final response = await transport(request.method, request.url, request.headers, request.body);
      return ManagementResponse(statusCode: response.statusCode, body: response.body);
    };
  }

  void _requireInitialized() {
    if (!_initialized) {
      throw const IAMException(
        ThunderIDErrorCode.sdkNotInitialized,
        'Call initialize() before using the SDK',
      );
    }
  }
}
