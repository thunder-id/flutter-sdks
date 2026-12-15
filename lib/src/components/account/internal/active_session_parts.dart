// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../../../account/session_display.dart';
import '../../../models/managed_session.dart';
import '../../management/internal/admin_context.dart';
import '../../management/internal/admin_inputs.dart';
import '../../management/internal/admin_parts.dart';

// Package-internal (not exported): the pieces of the active sessions widget that draw one session.

/// The icon for an operating system named by [describeUserAgent], or a generic one.
IconData sessionPlatformIcon(String? os) => switch (os) {
      'Windows' => Icons.desktop_windows_outlined,
      'macOS' => Icons.laptop_mac,
      'iOS' => Icons.phone_iphone,
      'Android' => Icons.phone_android,
      'ChromeOS' => Icons.laptop_chromebook,
      'Linux' => Icons.computer,
      _ => Icons.devices_other,
    };

/// A server timestamp as a local date and time, or the value itself when it does not parse.
String formatSessionTime(BuildContext context, String value, String unknown) {
  if (value.isEmpty) return unknown;
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final local = parsed.toLocal();
  final localizations = Localizations.of<MaterialLocalizations>(context, MaterialLocalizations);
  if (localizations == null) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }
  final time = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false,
  );
  return '${localizations.formatMediumDate(local)} $time';
}

/// Whether a logo URL from the server may be loaded: HTTPS with a host only.
bool isSafeLogoUrl(String? url) {
  if (url == null) return false;
  final uri = Uri.tryParse(url);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

/// An application of a session: its logo when it has an HTTPS one, otherwise its initials, and its
/// name.
class SessionParticipantChip extends StatelessWidget {
  final AdminContext ac;
  final ManagedSessionParticipant participant;

  const SessionParticipantChip({super.key, required this.ac, required this.participant});

  @override
  Widget build(BuildContext context) {
    final label = participant.appName ?? participant.appId;
    final logoUrl = participant.appLogoUrl;
    const size = 24.0;
    final initials = AdminAvatar(name: label, size: size);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
        decoration: BoxDecoration(
          color: ac.colors.background,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ac.colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: isSafeLogoUrl(logoUrl)
                  ? Image.network(
                      logoUrl!,
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => initials,
                    )
                  : initials,
            ),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: ac.colors.text, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// An inline confirmation: the question, a cancel button and a revoke button.
class SessionConfirm extends StatelessWidget {
  final AdminContext ac;
  final String message;
  final String identifier;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const SessionConfirm({
    super.key,
    required this.ac,
    required this.message,
    required this.identifier,
    required this.busy,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        // The prompt's text is the label, so assistive technology reads it once.
        container: true,
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(message, style: TextStyle(color: ac.colors.textSecondary)),
              AdminButton(
                ac: ac,
                label: ac.t('user.sessions.cancel'),
                identifier: '$identifier-cancel',
                variant: AdminButtonVariant.outline,
                onPressed: onCancel,
              ),
              AdminButton(
                ac: ac,
                label: ac.t('user.sessions.revoke'),
                identifier: '$identifier-confirm',
                variant: AdminButtonVariant.danger,
                onPressed: busy ? null : onConfirm,
              ),
            ],
          ),
        ),
      );
}

/// One session: a row naming its device that opens to show its IP address, when it signed in and
/// was last active, its applications, and, for a session other than the current one, the revoke
/// action.
class SessionRow extends StatelessWidget {
  final AdminContext ac;
  final String block;
  final ManagedSession session;
  final bool expanded;
  final bool confirming;
  final bool busy;
  final bool revoking;
  final VoidCallback onToggle;
  final VoidCallback? onAskRevoke;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const SessionRow({
    super.key,
    required this.ac,
    required this.block,
    required this.session,
    required this.expanded,
    required this.confirming,
    required this.busy,
    required this.revoking,
    required this.onToggle,
    required this.onAskRevoke,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ac.colors;
    final device = getSessionDeviceName(session, ac.t);
    final description = describeUserAgent(session.userAgent);
    final unknown = ac.t('user.sessions.unknown');
    final rowId = 'thunderid-admin-$block-row-${session.id}';
    final revokeId = 'thunderid-action-$block-revoke-${session.id}';
    final isCurrent = session.isCurrent == true;

    final header = Semantics(
      identifier: rowId,
      button: true,
      expanded: expanded,
      child: InkWell(
        key: Key(rowId),
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(sessionPlatformIcon(description.os), size: 22, color: colors.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(device, style: TextStyle(fontWeight: FontWeight.w600, color: colors.text, fontSize: 15)),
                      if (isCurrent) AdminBadge(ac: ac, label: ac.t('user.sessions.current')),
                    ],
                  ),
                ),
                ExcludeSemantics(
                  child: Icon(expanded ? Icons.expand_less : Icons.expand_more, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.border))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          if (expanded)
            Padding(
              key: Key('$rowId-details'),
              padding: const EdgeInsets.fromLTRB(46, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AdminDetailList(
                    ac: ac,
                    items: [
                      (ac.t('user.sessions.ip'), Text(getSessionIp(session) ?? unknown)),
                      (
                        ac.t('user.sessions.signed_in'),
                        Text(formatSessionTime(context, session.authenticatedAt, unknown)),
                      ),
                      (
                        ac.t('user.sessions.last_active'),
                        Text(formatSessionTime(context, session.lastActiveAt, unknown)),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 6),
                    child: Text(
                      ac.t('user.sessions.applications'),
                      style: TextStyle(color: colors.textSecondary, fontSize: 13),
                    ),
                  ),
                  if (session.participants.isEmpty)
                    Text(unknown, style: TextStyle(color: colors.text))
                  else
                    Semantics(
                      container: true,
                      label: ac.t('user.sessions.applications'),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final participant in session.participants)
                            SessionParticipantChip(ac: ac, participant: participant),
                        ],
                      ),
                    ),
                  if (onAskRevoke != null && !isCurrent)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AdminButton(
                          ac: ac,
                          label: ac.t('user.sessions.revoke_session'),
                          identifier: revokeId,
                          variant: AdminButtonVariant.dangerOutline,
                          isLoading: revoking,
                          onPressed: busy ? null : onAskRevoke,
                        ),
                      ),
                    ),
                  if (confirming)
                    SessionConfirm(
                      ac: ac,
                      message: ac.t('user.sessions.revoke.confirm', {'device': device}),
                      identifier: revokeId,
                      busy: busy,
                      onCancel: onCancel,
                      onConfirm: onConfirm,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Revokes run one at a time in call order; a repeat of the running or a waiting one is dropped. A `null` target is
/// every session but the current one.
class SessionRevokeQueue {
  bool _running = false;
  String? _current;
  final List<String?> _waiting = [];

  /// Whether a revoke is in flight.
  bool get isRunning => _running;

  /// The revoke in flight, while [isRunning].
  String? get current => _current;

  /// Adds a revoke and returns `true` when it should start now; it waits instead while another runs.
  bool add(String? target) {
    if ((_running && _current == target) || _waiting.contains(target)) return false;
    if (_running) {
      _waiting.add(target);
      return false;
    }
    _current = target;
    _running = true;
    return true;
  }

  /// Ends the revoke in flight and returns `true` when the next one, now [current], should start.
  bool finish() {
    if (_waiting.isEmpty) {
      _running = false;
      _current = null;
      return false;
    }
    _current = _waiting.removeAt(0);
    return true;
  }
}
