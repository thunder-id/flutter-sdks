// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import 'backend/backend_client.dart';
import 'backend/backend_http_client.dart';
import 'backend/http_transport.dart';
import 'backend/resolve_backend_endpoints.dart';
import 'channel/thunderid_channel.dart';
import 'management/management_transport.dart';
import 'management/permissions.dart';
import 'management/thunderid_management_client.dart';
import 'models/attribute_verification.dart';
import 'models/flow_models.dart';
import 'models/http_request.dart';
import 'models/management/agent.dart';
import 'models/management/json_reader.dart';
import 'models/management/management_page.dart';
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
  final DateTime Function() _now;
  bool _initialized = false;
  bool _isLoading = false;
  String? _afterSignOutUrl;
  ThunderIDConfig? _config;
  ThunderIDManagementClient? _management;
  ClientTelemetry? _telemetry;

  BackendClient? _backend;
  BackendHttpClient? _backendHttp;
  void Function()? _stopBackendWatch;
  final List<void Function()> _signOutListeners = [];

  /// [httpTransport] and [clock] replace the HTTP transport and the clock used when sign-in runs
  /// on a backend. They exist for tests.
  ThunderIDClient({
    ThunderIDChannel? channel,
    HttpTransport? httpTransport,
    DateTime Function()? clock,
  })  : _channel = channel ?? ThunderIDChannel(),
        _httpTransport = httpTransport ?? ioHttpTransport,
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
    final result = await _channel.invoke<bool>('initialize', config.toMap());
    _initialized = result ?? false;
    if (_initialized) {
      _config = config;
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
    _isLoading = true;
    try {
      final Map<dynamic, dynamic> result;
      try {
        result = await _channel.invokeMap('signIn', {
          'payload': payload.toMap(),
          'request': request.toMap(),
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
    final result = await _channel.invokeMap('performPasskeyAuthentication', {
      'requestOptionsJson': requestOptionsJson,
    });
    return result.cast<String, String>();
  }

  /// Performs a native WebAuthn attestation ceremony (registers a new passkey) after the server
  /// responded with `passkeyCreationOptions` in `data.additionalData`, and returns the flat
  /// `credentialId`/`clientDataJSON`/`attestationObject` input map to resubmit via [signIn].
  Future<Map<String, String>> performPasskeyRegistration({required String creationOptionsJson}) async {
    _requireInitialized();
    _refuseOnBackend('performPasskeyRegistration');
    final result = await _channel.invokeMap('performPasskeyRegistration', {
      'creationOptionsJson': creationOptionsJson,
    });
    return result.cast<String, String>();
  }

  /// Builds the redirect-based sign-in URL. Open this in an in-app browser or
  /// custom tab, then call [handleRedirectCallback] with the callback URL.
  ///
  /// When sign-in runs on a backend, this is the backend's sign-in URL, bound to a fresh PKCE
  /// pair; [options] do not apply to it. [signInWithRedirect] opens it and completes sign-in.
  Future<String> buildSignInUrl({SignInOptions? options}) async {
    _requireInitialized();
    final backend = _backend;
    if (backend != null) return backend.buildSignInUrl();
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
    final callbackUrl = await _channel.invoke<String>('openAuthSession', {'url': url});
    if (callbackUrl == null || callbackUrl.isEmpty) {
      throw const IAMException(ThunderIDErrorCode.invalidRedirectUri, 'The browser session returned no callback');
    }
    return handleRedirectCallback(callbackUrl);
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
        return await backend.signOut() ?? _afterSignOutUrl ?? '/';
      }
      final result = await _channel.invoke<String>('signOut', {
        if (options != null) 'options': options.toMap(),
        if (sessionId != null) 'sessionId': sessionId,
      });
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

  // ── Registration ──────────────────────────────────────────────────────────

  Future<EmbeddedFlowResponse> signUp({
    EmbeddedSignInPayload? payload,
    EmbeddedFlowRequestConfig? request,
  }) async {
    _requireInitialized();
    _refuseOnBackend('signUp');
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
    final result = await _channel.invokeMap('getUserProfile', options);
    return UserProfile.fromMap(result);
  }

  /// Attribute schema describing which profile fields exist and how they validate,
  /// from `GET /users/me/meta`.
  Future<Map<String, AttributeSchema>> getUserSchema() async {
    _requireInitialized();
    _refuseOnBackend('getUserSchema');
    final result = await _channel.invokeMap('getUserSchema');
    return {
      for (final entry in result.entries)
        entry.key.toString(): AttributeSchema.fromMap(entry.value as Map),
    };
  }

  /// Saves [payload] as the signed-in user's attributes via `PUT /users/me`.
  ///
  /// The server replaces the whole attribute set, so [payload] must carry every
  /// attribute the profile should keep, not just the edited one.
  ///
  /// Changing an `email` or `mobile` attribute needs a recent sign-in. An older one fails with
  /// [ThunderIDErrorCode.stepUpRequired]; call [reauthenticate] with its
  /// [IAMException.authenticationChallenge] `maxAge`, then retry.
  Future<UserProfile> updateUserProfile(Map<String, dynamic> payload) async {
    _requireInitialized();
    _refuseOnBackend('updateUserProfile');
    final result = await _channel.invokeMap('updateUserProfile', {
      'payload': payload,
    });
    return UserProfile.fromMap(result);
  }

  /// Changes one of the signed-in user's own credentials via
  /// `POST /users/me/update-credentials`, sending `{name, currentValue, newValue}`.
  ///
  /// When the user holds the credential, the server checks [currentValue] against it: a missing
  /// value fails with server code `USR-1047` and a wrong one with `USR-1048` (read
  /// [IAMException.serverError]). When the user has not set one yet, leave [currentValue] empty;
  /// the server then asks for a recent sign-in, and an older one fails with
  /// [ThunderIDErrorCode.stepUpRequired] (server code `AUTH-4011`) and an
  /// [IAMException.authenticationChallenge] whose `maxAge` says how recent; call [reauthenticate],
  /// then retry.
  /// [currentValue] is sent only when it is not empty. Replacing a held credential ends the
  /// user's sessions and revokes their tokens, so the user signs in again afterwards.
  ///
  /// Throws [ThunderIDErrorCode.invalidInput] before any request when [attribute] is blank or
  /// [newValue] is empty.
  Future<void> updateUserCredentials({
    String attribute = 'password',
    String? currentValue,
    required String newValue,
  }) async {
    _requireInitialized();
    _refuseOnBackend('updateUserCredentials');
    if (attribute.trim().isEmpty) {
      throw const IAMException(ThunderIDErrorCode.invalidInput, 'The credential name is required');
    }
    if (newValue.isEmpty) {
      throw const IAMException(ThunderIDErrorCode.invalidInput, 'The new credential value is required');
    }
    await _channel.invoke<void>('updateUserCredentials', {
      'attribute': attribute,
      if (currentValue != null && currentValue.isNotEmpty) 'currentValue': currentValue,
      'newValue': newValue,
    });
  }

  /// Signs the signed-in user in again so the session meets a [ThunderIDErrorCode.stepUpRequired]
  /// challenge. Retry the refused call afterwards.
  ///
  /// The native SDK runs a sign-in in the system browser with `max_age` set to [maxAge] (or
  /// `prompt=login` when it is `null`) and `id_token_hint`, checks that the new ID token's
  /// subject is the signed-in user, and only then replaces the session's tokens. A sign-in that
  /// fails, is canceled or returns another user throws and leaves the session as it was. It
  /// never refreshes the token instead, since a refreshed token keeps the original sign-in time.
  ///
  /// Redirect mode only: [reauthenticationMethod] says when to run the sign-in flow instead. When
  /// sign-in runs on a backend, it throws [ThunderIDErrorCode.operationNotSupported]. Returns the
  /// signed-in user.
  Future<User> reauthenticate({int? maxAge}) async {
    return _reauthenticate(maxAge);
  }

  /// How the signed-in user signs in again after [ThunderIDErrorCode.stepUpRequired]: in the browser
  /// with [reauthenticate] for a redirect session, by running the sign-in flow again with
  /// `EmbeddedFlowRequestConfig.reauthentication` for an app-native one, and not at all when sign-in
  /// runs on a backend.
  Future<ReauthenticationMethod> reauthenticationMethod() async {
    _requireInitialized();
    if (_backend != null) return ReauthenticationMethod.unavailable;
    final method = await _channel.invoke<String>('reauthenticationMethod');
    return ReauthenticationMethod.values.firstWhere(
      (value) => value.name == method,
      orElse: () => ReauthenticationMethod.unavailable,
    );
  }

  Future<User> _reauthenticate(int? maxAge) async {
    _requireInitialized();
    _refuseOnBackend('reauthenticate');
    final result = await _channel.invokeMap('reauthenticate', {
      if (maxAge != null) 'maxAge': maxAge,
    });
    return User.fromMap(result);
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
    return Agent.fromJson(readMap(await _channel.invokeMap('getMeAgent', {'id': id})));
  }

  /// Replaces the part of one of the signed-in user's personal agents its owner may change, through
  /// `PUT /users/me/agents/{id}`. [PersonalAgentFormValues.updateRequest] builds [request].
  Future<Agent> updateMeAgent(String id, UpdateMeAgentRequest request) async {
    _requireInitialized();
    _refuseOnBackend('updateMeAgent');
    final result = await _channel.invokeMap('updateMeAgent', {'id': id, 'request': request.toJson()});
    return Agent.fromJson(readMap(result));
  }

  /// Deletes one of the signed-in user's personal agents, through `DELETE /users/me/agents/{id}`.
  Future<void> deleteMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('deleteMeAgent');
    await _channel.invoke<void>('deleteMeAgent', {'id': id});
  }

  /// Places the signed-in user's own suspension on one of their agents. Any other suspension, such
  /// as the organization's, is unaffected.
  Future<void> suspendMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('suspendMeAgent');
    await _channel.invoke<void>('suspendMeAgent', {'id': id});
  }

  /// Lifts the signed-in user's own suspension of one of their agents, leaving any other suspension
  /// in force. [MeAgentSuspensionAction.available] tells whether the user holds one.
  Future<void> unsuspendMeAgent(String id) async {
    _requireInitialized();
    _refuseOnBackend('unsuspendMeAgent');
    await _channel.invoke<void>('unsuspendMeAgent', {'id': id});
  }

  /// Places the signed-in user's own suspension on every agent they own, at once.
  Future<SuspendAllMeAgentsResponse> suspendAllMeAgents() async {
    _requireInitialized();
    _refuseOnBackend('suspendAllMeAgents');
    return SuspendAllMeAgentsResponse.fromJson(readMap(await _channel.invokeMap('suspendAllMeAgents')));
  }

  // ── Flow Meta ─────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getFlowMeta(
    String applicationId, {
    String language = 'en-US',
  }) async {
    _requireInitialized();
    _refuseOnBackend('getFlowMeta');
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
  /// A URL under [ThunderIDConfig.baseUrl] (or a path starting with `/`) goes through the
  /// backend's proxy with the session handle; the backend attaches the access token. A URL under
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
  /// [ThunderIDConfig.http]'s fetcher, when set, as the transport.
  ThunderIDManagementClient get management {
    _requireInitialized();
    final config = _config!;
    final fetcher = config.http?.fetcher ??
        createAuthenticatedFetcher(getAccessToken, allowInsecureConnections: config.allowInsecureConnections);
    return _management ??= ThunderIDManagementClient(
      baseUrl: config.baseUrl,
      endpoints: config.endpoints?.collections ?? const {},
      // Every call that does not pass its own fetcher is reported to the telemetry, when it is on.
      fetcher: _telemetry?.observe(fetcher) ?? fetcher,
      accessTokenProvider: getAccessToken,
      allowInsecureConnections: config.allowInsecureConnections,
    );
  }

  /// The permissions the signed-in user's access token carries, read from its `scope`/`scopes`
  /// claim. Decoded, not verified: use it only to decide what to show, and test a requirement
  /// against it with [hasPermission].
  Future<List<String>> getGrantedPermissions({String? sessionId}) async =>
      getTokenPermissions(await getAccessToken(sessionId: sessionId));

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
      baseUrl: config.baseUrl,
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

  void _notifySignedOut() {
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

  void _requireInitialized() {
    if (!_initialized) {
      throw const IAMException(
        ThunderIDErrorCode.sdkNotInitialized,
        'Call initialize() before using the SDK',
      );
    }
  }
}
