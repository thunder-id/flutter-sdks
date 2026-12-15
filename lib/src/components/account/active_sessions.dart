// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../account/session_display.dart';
import '../../api/management/management_display.dart';
import '../../models/managed_session.dart';
import '../../models/preferences.dart';
import '../../state/management_resources.dart';
import '../../state/resource_notifiers.dart';
import '../management/admin_render_state.dart';
import '../management/internal/admin_connected.dart';
import '../management/internal/admin_context.dart';
import '../management/internal/admin_inputs.dart';
import '../management/internal/admin_parts.dart';
import 'internal/active_session_parts.dart';

/// What [BaseActiveSessions] hands its `builder`, so the sessions can be shown with any UI.
class ActiveSessionsState {
  /// The sessions, the current one first.
  final List<ManagedSession> sessions;

  /// How many sessions the user has in all, not only the listed page.
  final int totalResults;
  final bool isLoading;

  /// A translated message, or `null` when there is nothing to report.
  final String? error;

  /// Revokes one session. `null` when the app has not allowed it. Offer it for every session but
  /// the current one, and ask for confirmation first.
  final ValueChanged<String>? onRevoke;

  /// Revokes every session but the current one. `null` when the app has not allowed it, or when
  /// there is no other session. Ask for confirmation first.
  final VoidCallback? onRevokeOthers;
  final String? revokingSessionId;
  final bool revokingOthers;

  const ActiveSessionsState({
    required this.sessions,
    required this.totalResults,
    required this.isLoading,
    required this.error,
    required this.onRevoke,
    required this.onRevokeOthers,
    required this.revokingSessionId,
    required this.revokingOthers,
  });
}

/// The signed-in user's sessions, rendered from the data it is given. Each session is a row naming
/// its device, which opens to show its IP address, when it signed in and was last active, and its
/// applications. With [onRevoke], an opened session other than the current one can be revoked, and
/// with [onRevokeOthers] every other session at once, each after a confirmation.
/// [ActiveSessions] loads the data for you.
class BaseActiveSessions extends StatefulWidget {
  final List<ManagedSession> sessions;

  /// How many sessions the user has in all, when [sessions] is one page of them. Defaults to the
  /// number of [sessions].
  final int? totalResults;
  final bool isLoading;

  /// An already-translated error message. Never pass the server's text here.
  final String? error;

  /// Called with a session's ID once the user confirms revoking it. The action is hidden when
  /// omitted.
  final ValueChanged<String>? onRevoke;

  /// Called once the user confirms revoking every session but the current one. The action is
  /// hidden when omitted.
  final VoidCallback? onRevokeOthers;

  /// The session whose revoke is in flight.
  final String? revokingSessionId;

  /// Whether revoking every other session is in flight.
  final bool revokingOthers;

  /// Overrides the "Active sessions" heading. Pass an empty string to omit it.
  final String? title;

  /// Whether to wrap the list in a bordered card.
  final bool cardLayout;
  final ThunderIDPreferences? preferences;

  /// Builds custom UI in place of the default list, from the sessions, the loading and error
  /// state, and the revoke actions the app allowed.
  final AdminWidgetBuilder<ActiveSessionsState>? builder;

  const BaseActiveSessions({
    super.key,
    this.sessions = const [],
    this.totalResults,
    this.isLoading = false,
    this.error,
    this.onRevoke,
    this.onRevokeOthers,
    this.revokingSessionId,
    this.revokingOthers = false,
    this.title,
    this.cardLayout = false,
    this.preferences,
    this.builder,
  });

  @override
  State<BaseActiveSessions> createState() => _BaseActiveSessionsState();
}

class _BaseActiveSessionsState extends State<BaseActiveSessions> {
  static const String _block = 'active-sessions';

  /// Marks the confirmation for revoking every other session. Session IDs are never empty.
  static const String _allOthers = '';

  /// The session awaiting confirmation, or [_allOthers].
  String? _confirming;

  /// The session whose details are open. One at a time, so a long list stays short.
  String? _expandedId;

  @override
  void didUpdateWidget(BaseActiveSessions oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A session that turns current can't be revoked, so its confirmation closes and stays closed.
    final confirming = _confirming;
    if (confirming != null &&
        confirming != _allOthers &&
        !widget.sessions.any((session) => session.id == confirming && session.isCurrent != true)) {
      _confirming = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ac = AdminContext.of(context, widget.preferences);
    final description = describeSessionList(widget.sessions, widget.totalResults, ac.t);
    final revokeOthers = description.hasOtherSessions ? widget.onRevokeOthers : null;
    final builder = widget.builder;
    if (builder != null) {
      return builder(
        context,
        ActiveSessionsState(
          sessions: description.sessions,
          totalResults: description.totalResults,
          isLoading: widget.isLoading,
          error: widget.error,
          onRevoke: widget.onRevoke,
          onRevokeOthers: revokeOthers,
          revokingSessionId: widget.revokingSessionId,
          revokingOthers: widget.revokingOthers,
        ),
      );
    }

    final busy = widget.revokingOthers || widget.revokingSessionId != null;
    final onRevoke = widget.onRevoke;
    const revokeOthersId = 'thunderid-action-$_block-revokeOthers';
    final section = AdminSection(
      ac: ac,
      block: _block,
      title: widget.title ?? ac.t('user.sessions.heading'),
      description: description.summary,
      actions: [
        if (revokeOthers != null)
          AdminButton(
            ac: ac,
            label: ac.t('user.sessions.revoke_others'),
            identifier: revokeOthersId,
            variant: AdminButtonVariant.dangerOutline,
            isLoading: widget.revokingOthers,
            onPressed: busy ? null : () => setState(() => _confirming = _allOthers),
          ),
      ],
      children: [
        if (revokeOthers != null && _confirming == _allOthers)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SessionConfirm(
              ac: ac,
              message: ac.t('user.sessions.revoke_others.confirm'),
              identifier: revokeOthersId,
              busy: busy,
              onCancel: () => setState(() => _confirming = null),
              onConfirm: () {
                setState(() => _confirming = null);
                revokeOthers();
              },
            ),
          ),
        if (widget.error != null) AdminAlert(ac: ac, message: widget.error!, block: _block),
        if (widget.isLoading && widget.sessions.isEmpty) AdminLoading(ac: ac),
        if (!widget.isLoading && widget.sessions.isEmpty && widget.error == null)
          AdminMuted(ac: ac, text: ac.t('user.sessions.empty')),
        for (final session in description.sessions)
          SessionRow(
            key: ValueKey(session.id),
            ac: ac,
            block: _block,
            session: session,
            expanded: _expandedId == session.id,
            confirming: _confirming == session.id && session.isCurrent != true,
            busy: busy,
            revoking: widget.revokingSessionId == session.id,
            onToggle: () => setState(() {
              _expandedId = _expandedId == session.id ? null : session.id;
              // A confirmation belongs to the open session, so it closes with it.
              if (_confirming != _allOthers) _confirming = null;
            }),
            onAskRevoke: onRevoke == null ? null : () => setState(() => _confirming = session.id),
            onCancel: () => setState(() => _confirming = null),
            onConfirm: () {
              setState(() => _confirming = null);
              onRevoke?.call(session.id);
            },
          ),
      ],
    );

    if (!widget.cardLayout) return section;
    return Container(
      key: const Key('thunderid-admin-$_block-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ac.colors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ac.colors.border),
      ),
      child: section,
    );
  }
}

/// The signed-in user's active sessions, loaded through `/users/me/sessions`. The user can revoke
/// any session but the current one, or every other one at once, after confirming; the list then
/// reloads.
class ActiveSessions extends StatefulWidget {
  /// The most sessions to list, from 1 to 100. Defaults to the server's page size. Only this first
  /// page is listed; sessions beyond it can still be revoked with "Revoke all others".
  final int? limit;
  final String? title;

  /// Whether to wrap the list in a bordered card.
  final bool cardLayout;
  final ThunderIDPreferences? preferences;

  /// Builds custom UI in place of the default list. See [BaseActiveSessions.builder].
  final AdminWidgetBuilder<ActiveSessionsState>? builder;

  const ActiveSessions({
    super.key,
    this.limit,
    this.title,
    this.cardLayout = true,
    this.preferences,
    this.builder,
  });

  @override
  State<ActiveSessions> createState() => _ActiveSessionsState();
}

class _ActiveSessionsState extends AdminConnectedState<ActiveSessions> {
  ResourceQuery<ManagedSessionListResponse>? _sessions;
  ResourceMutation<String?, ManagedSessionRevocationResponse>? _revoke;

  final SessionRevokeQueue _queue = SessionRevokeQueue();

  @override
  void bind(ManagementResources resources) {
    final sessions = thunder!.sessionResources;
    _sessions = own(sessions.meSessionsQuery(limit: widget.limit));
    _revoke = own(sessions.revokeMeSessionMutation());
  }

  @override
  void didUpdateWidget(ActiveSessions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.limit != widget.limit) rebind();
  }

  void _run(String? sessionId) {
    final revoke = _revoke;
    if (revoke == null || !_queue.add(sessionId)) return;
    setState(() {});
    unawaited(_drain(revoke));
  }

  Future<void> _drain(ResourceMutation<String?, ManagedSessionRevocationResponse> revoke) async {
    do {
      await revoke.mutate(_queue.current);
    } while (mounted && _queue.finish());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ac = AdminContext.of(context, widget.preferences);
    final query = _sessions;
    final revoke = _revoke;
    return BaseActiveSessions(
      sessions: query?.data?.sessions ?? const [],
      totalResults: query?.data?.totalResults,
      isLoading: query?.isLoading ?? !providerFailed,
      error: providerFailed
          ? ac.t('user.sessions.load.error')
          : toManagementErrorMessage(ac.t, revoke?.error, 'user.sessions.revoke.error') ??
              toManagementErrorMessage(ac.t, query?.error, 'user.sessions.load.error'),
      onRevoke: revoke == null ? null : _run,
      onRevokeOthers: revoke == null ? null : () => _run(null),
      revokingSessionId: _queue.isRunning ? _queue.current : null,
      revokingOthers: _queue.isRunning && _queue.current == null,
      title: widget.title,
      cardLayout: widget.cardLayout,
      preferences: widget.preferences,
      builder: widget.builder,
    );
  }
}
