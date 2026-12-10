// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/management/thunderid_management_client.dart';
import '../i18n/thunderid_i18n.dart';
import '../models/management/project.dart';
import '../models/organization_unit_switch.dart';
import '../models/preferences.dart';
import '../models/thunderid_config.dart';
import '../models/user.dart';
import '../models/user_profile.dart';
import '../state/granted_permissions.dart';
import '../state/management_resources.dart';
import '../state/passkey_resources.dart';
import '../state/personal_agent_resources.dart';
import '../state/session_resources.dart';
import '../thunderid_client.dart';

/// Provides a [ThunderIDClient] and reactive authentication state to the widget tree.
///
/// Wrap your root widget with [ThunderIDProvider]:
/// ```dart
/// ThunderIDProvider(
///   config: ThunderIDConfig(baseUrl: '...', clientId: '...'),
///   child: MyApp(),
/// )
/// ```
class ThunderIDProvider extends StatefulWidget {
  final ThunderIDConfig config;
  final Widget child;
  final ThunderIDClient? client;

  const ThunderIDProvider({
    super.key,
    required this.config,
    required this.child,
    this.client,
  });

  static ThunderIDState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ThunderIDScope>();
    assert(scope != null, 'No ThunderIDProvider found in widget tree');
    return scope!.state;
  }

  /// Like [of], but returns `null` when there is no [ThunderIDProvider] above [context].
  static ThunderIDState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ThunderIDScope>()?.state;

  @override
  State<ThunderIDProvider> createState() => ThunderIDState();
}

class ThunderIDState extends State<ThunderIDProvider> with WidgetsBindingObserver {
  late final ThunderIDClient client;
  late final ThunderIDI18n i18n;
  bool _initialized = false;
  bool _isLoading = false;
  User? _user;
  String? _error;
  Project? _currentProject;
  void Function()? _removeSignOutListener;

  bool get initialized => _initialized;
  bool get isLoading => _isLoading;
  User? get user => _user;
  bool get isSignedIn => _user != null;
  String? get error => _error;
  ThunderIDPreferences? get preferences => widget.config.preferences;

  /// The configuration the provider initialized the client with.
  ThunderIDConfig get config => widget.config;

  /// Mirrors [ThunderIDConfig.fetchUserProfile]. Off when sign-in runs on a backend: the profile
  /// comes from the claims the backend's session reports.
  bool get fetchUserProfileEnabled => widget.config.fetchUserProfile && widget.config.endpoints?.backend == null;

  ManagementResources? _managementResources;

  /// Bumped whenever the session moves to another organization unit or user, or ends, so a
  /// profile or user read started before that is not merged into the new session's user, and
  /// dependents rebind their management state.
  int _profileGeneration = 0;

  /// Bumped by every [refresh], so only the most recent one applies its answer.
  int _refreshRequest = 0;

  /// [ThunderIDClient.sessionsEnded] as of the session the provider holds, so a refresh can tell a
  /// new session of the same user, such as after a sign-out and sign-in through [client], from the
  /// same one.
  int _sessionsEnded = 0;

  /// Management operations, authorized with the signed-in user's access token. Available once
  /// [initialized] is true; see [ThunderIDClient.management].
  ThunderIDManagementClient get management => client.management;

  /// The shared state layer over [management]: queries and mutations created from it reload
  /// each other. Available once [initialized] is true.
  ManagementResources get managementResources => _managementResources ??= ManagementResources(management);

  PersonalAgentResources? _personalAgentResources;

  /// The state layer over the signed-in user's own agents. It shares [managementResources]'
  /// invalidator, so writes through either reload the reads they affect. Available once
  /// [initialized] is true.
  PersonalAgentResources get personalAgentResources =>
      _personalAgentResources ??= PersonalAgentResources(client, invalidator: managementResources.invalidator);

  SessionResources? _sessionResources;

  /// The state layer over the signed-in user's own sessions. It shares [managementResources]'
  /// invalidator. Available once [initialized] is true.
  SessionResources get sessionResources =>
      _sessionResources ??= SessionResources(client, invalidator: managementResources.invalidator);

  PasskeyResources? _passkeyResources;

  /// The state layer over the signed-in user's own passkeys. It shares [managementResources]'
  /// invalidator. Available once [initialized] is true.
  PasskeyResources get passkeyResources =>
      _passkeyResources ??= PasskeyResources(client, invalidator: managementResources.invalidator);

  /// A [GrantedPermissionsNotifier] over the signed-in user's access token. The caller owns and
  /// disposes it.
  GrantedPermissionsNotifier grantedPermissions() =>
      GrantedPermissionsNotifier(() => client.getAccessToken(), signedIn: initialized && isSignedIn);

  /// The organization unit the signed-in user belongs to, from the `ouId` claim, used by the
  /// admin create components when the application does not pass one.
  String? get defaultOuId {
    final value = _user?.claims['ouId'];
    return value is String && value.isNotEmpty ? value : null;
  }

  /// The project chosen as the current one, through a [ProjectSwitcher] or [setCurrentProject].
  ///
  /// Client-side context, not a sign-in: tokens and the session do not change with it, and it is
  /// kept in memory only. A project is not an organization unit; only applications and agents take
  /// one. While it is set, [ApplicationList] and [AgentList] list the project's applications and
  /// agents, and [ApplicationCreate] and [AgentCreate] given no organization unit create in it.
  Project? get currentProject => _currentProject;

  /// Makes [project] the current project, or clears it with `null`. Widgets that read
  /// [currentProject] rebuild.
  void setCurrentProject(Project? project) {
    if (!mounted || identical(_currentProject, project)) return;
    setState(() => _currentProject = project);
  }

  @override
  void initState() {
    super.initState();
    client = widget.client ?? ThunderIDClient();
    i18n = ThunderIDI18n(widget.config.preferences?.i18n);
    // A session that ends elsewhere, such as a sign-out in another app, clears the user.
    _removeSignOutListener = client.onSignOut(() {
      if (!mounted) return;
      setState(() {
        if (_user != null) _resetSessionScope();
        _user = null;
        _sessionsEnded = client.sessionsEnded;
      });
    });
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  /// Sends the waiting telemetry events when the app moves to the background, where it may be
  /// stopped before the next batch.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Not gated on the provider's own initialization: events can be waiting while it reads the
    // session, and the flush does nothing when telemetry is off.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      unawaited(client.flushTelemetry());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removeSignOutListener?.call();
    if (widget.client == null) client.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    setState(() => _isLoading = true);
    try {
      await client.initialize(widget.config).timeout(const Duration(seconds: 15));
      final signedIn = await client.isSignedIn().timeout(const Duration(seconds: 10));
      if (signedIn) {
        _user = await client.getUser().timeout(const Duration(seconds: 10));
        _sessionsEnded = client.sessionsEnded;
        _syncUserProfile();
      }
      _initialized = true;
      _error = null;
    } on TimeoutException {
      _error = 'Initialization timed out. Verify THUNDERID_BASE_URL and that the ThunderID server is reachable.';
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> refresh() async {
    if (!_initialized) return;
    setState(() => _isLoading = true);
    // A switch that lands while this read is in flight makes its answer the previous unit's.
    final generation = _profileGeneration;
    // Replies to overlapping refreshes come back in any order, so an older one must not overwrite
    // a newer one's answer, nor reset the session scope it is reading.
    final request = ++_refreshRequest;
    bool applies() => request == _refreshRequest && generation == _profileGeneration;
    try {
      final signedIn = await client.isSignedIn();
      final user = signedIn ? await client.getUser() : null;
      if (applies()) {
        // A sign-out, a sign-in, another user's session or another organization unit: what was
        // loaded belongs to the previous session, so it starts over and mounted components bind again.
        final sessionsEnded = client.sessionsEnded;
        if (_isOtherSession(_user, user) || sessionsEnded != _sessionsEnded) _resetSessionScope();
        _sessionsEnded = sessionsEnded;
        _user = user;
        if (signedIn) _syncUserProfile();
        _error = null;
      }
    } catch (e) {
      if (applies()) _error = e.toString();
    } finally {
      if (mounted && request == _refreshRequest) setState(() => _isLoading = false);
    }
  }

  /// Switches the session to the organization unit [ouId] with [ThunderIDClient.switchOrganizationUnit],
  /// and on success replaces [user] with the user read again, so every widget below sees the new
  /// unit without signing in again. The management state starts over for the new unit: mounted
  /// admin components load again, and reads started before the switch are dropped.
  ///
  /// When the switch fails, the session is read again before the error is rethrown, since a
  /// backend may have moved it to the unit, or ended it, before the failure.
  Future<OrganizationUnitSwitchResult> switchOrganizationUnit(
    String ouId, {
    SwitchOrganizationUnitOptions options = const SwitchOrganizationUnitOptions(),
  }) async {
    final OrganizationUnitSwitchResult result;
    try {
      result = await client.switchOrganizationUnit(ouId, options: options);
    } catch (_) {
      if (mounted) await _resyncAfterFailedSwitch();
      rethrow;
    }
    if (result is OrganizationUnitSwitched && mounted) {
      final user = result.user;
      setState(() {
        _resetSessionScope();
        _user = user;
      });
      _syncUserProfile();
    }
    return result;
  }

  /// Starts the session-scoped state over: profile reads and management results that belong to
  /// the previous unit or user are dropped, and mounted admin components bind to new resources.
  /// Runs on an organization-unit switch, a sign-in, a sign-out and a change of user.
  void _resetSessionScope() {
    _profileGeneration++;
    _managementResources = null;
    _personalAgentResources = null;
    _sessionResources = null;
    // A registration still in flight for the ended session must not open the device prompt.
    _passkeyResources?.close();
    _passkeyResources = null;
  }

  /// Whether [next] is a different session from [previous]: signed in or out, another user, or
  /// another organization unit, such as after `client.switchOrganizationUnit`.
  static bool _isOtherSession(User? previous, User? next) =>
      (previous == null) != (next == null) ||
      previous?.sub != next?.sub ||
      previous?.claims['ouId'] != next?.claims['ouId'];

  /// Reads the user again after a failed switch. When the session now belongs to another unit,
  /// or has ended, the session-scoped state starts over; otherwise nothing changes.
  Future<void> _resyncAfterFailedSwitch() async {
    final previousOuId = defaultOuId;
    final generation = _profileGeneration;
    User? user;
    try {
      user = await client.isSignedIn() ? await client.getUser() : null;
    } catch (_) {
      // The session could not be read either: keep the user and let the next refresh settle it.
      return;
    }
    if (!mounted || generation != _profileGeneration) return;
    final ouId = user?.claims['ouId'];
    if (user != null && ouId == previousOuId) return;
    setState(() {
      _resetSessionScope();
      _user = user;
    });
    if (user != null) _syncUserProfile();
  }

  /// Merges [profile]'s attributes into the cached user's claims, so widgets reading
  /// [user] reflect a freshly saved edit without waiting for the next sign-in.
  void mergeUserProfile(UserProfile profile) {
    final current = _user;
    if (current == null || !mounted) return;
    final merged = User({...current.claims, ...profile.attributes});
    setState(() => _user = merged);
    // Write through to the native cache as well: getUser() short-circuits on it,
    // so a later refresh() would otherwise resurrect the pre-merge claims.
    unawaited(client.setCachedUser(merged).catchError((Object _) {}));
  }

  /// Reads `/users/me` again and merges it into [user], as after a verification the server
  /// recorded. Returns the profile, or null when it could not be read or [fetchUserProfileEnabled]
  /// is off: a failed read leaves the status stale, not broken.
  Future<UserProfile?> reloadUserProfile() async {
    if (!fetchUserProfileEnabled) return null;
    final generation = _profileGeneration;
    try {
      final profile = await client.getUserProfile();
      if (generation != _profileGeneration) return null;
      mergeUserProfile(profile);
      return profile;
    } catch (_) {
      return null;
    }
  }

  /// Pulls `/users/me` in the background and merges it into [user].
  ///
  /// Deliberately fire-and-forget: sign-in has already succeeded by this point, so a
  /// profile fetch failure must not be surfaced as an auth [error]. The profile view
  /// reports its own load failures.
  void _syncUserProfile() {
    if (!fetchUserProfileEnabled) return;
    final generation = _profileGeneration;
    unawaited(
      client.getUserProfile().then((profile) {
        if (generation == _profileGeneration) mergeUserProfile(profile);
      }).catchError((Object _) {}),
    );
  }

  /// Switches the active locale for UI component labels.
  void setLocale(String locale) {
    i18n.setLocale(locale);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => _ThunderIDScope(
        state: this,
        user: user,
        isSignedIn: isSignedIn,
        isLoading: isLoading,
        error: error,
        activeLocale: i18n.activeLocale,
        sessionGeneration: _profileGeneration,
        currentProject: _currentProject,
        child: widget.child,
      );
}

/// Captures the [ThunderIDProvider] above [from] for a page pushed on a navigator that may sit
/// above it. The page keeps the provider's state object, but the user, sign-in and locale values as
/// they were at capture, so it suits short-lived pages. Not exported.
Widget Function(Widget child) captureThunderIDProvider(BuildContext from) {
  final scope = from.getInheritedWidgetOfExactType<_ThunderIDScope>();
  if (scope == null) return (child) => child;
  return (child) => _ThunderIDScope(
        state: scope.state,
        user: scope.user,
        isSignedIn: scope.isSignedIn,
        isLoading: scope.isLoading,
        error: scope.error,
        activeLocale: scope.activeLocale,
        sessionGeneration: scope.sessionGeneration,
        currentProject: scope.currentProject,
        child: child,
      );
}

class _ThunderIDScope extends InheritedWidget {
  final ThunderIDState state;
  final User? user;
  final bool isSignedIn;
  final bool isLoading;
  final String? error;
  final String activeLocale;
  final Project? currentProject;

  /// Changes when the session moves to another organization unit or user, or ends, so dependents
  /// rebind their management state even when the user read again compares equal.
  final int sessionGeneration;

  const _ThunderIDScope({
    required this.state,
    required this.user,
    required this.isSignedIn,
    required this.isLoading,
    required this.error,
    required this.activeLocale,
    required this.sessionGeneration,
    required this.currentProject,
    required super.child,
  });

  @override
  bool updateShouldNotify(_ThunderIDScope oldWidget) =>
      // Compared by identity: merging a profile swaps in a new User whose claims
      // changed while isSignedIn stayed true, and dependents must still rebuild.
      !identical(user, oldWidget.user) ||
      isSignedIn != oldWidget.isSignedIn ||
      isLoading != oldWidget.isLoading ||
      error != oldWidget.error ||
      activeLocale != oldWidget.activeLocale ||
      sessionGeneration != oldWidget.sessionGeneration ||
      !identical(currentProject, oldWidget.currentProject);
}
