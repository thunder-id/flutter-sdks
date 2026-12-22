// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';

import '../../../api/management/user_credential_reset.dart';
import '../../../models/management/administration.dart';
import '../../../models/management/managed_user.dart';
import 'admin_context.dart';
import 'admin_inputs.dart';
import 'admin_parts.dart';

// Package-internal (not exported): the administrator-initiated credential reset parts of the user
// details.

/// What the user details offer for the credential reset: the [credentials] shown, whether the
/// reset is [isHeld] for the account's status, and the [send] action, `null` while held or blocked.
typedef CredentialResetOffer = ({List<String> credentials, bool isHeld, ValueChanged<String>? send});

/// Offers [resettableCredentials] only for a writable [user] with [onSend] set, and sends only an
/// offered name.
CredentialResetOffer credentialResetOffer(
  ManagedUser? user,
  List<String> resettableCredentials,
  ValueChanged<String>? onSend, {
  required bool isBlocked,
}) {
  final credentials = user != null && !user.isReadOnly && onSend != null ? resettableCredentials : const <String>[];
  final isHeld = AdminCredentialReset.isHeld(user?.status?.value);
  return (
    credentials: credentials,
    isHeld: isHeld,
    send: onSend == null || credentials.isEmpty || isHeld || isBlocked
        ? null
        : (name) {
            if (credentials.contains(name)) onSend(name);
          },
  );
}

/// The reset flow handle to send a link through, or `null` when the action is off or the server
/// names none.
String? adminCredentialResetFlowHandle({required bool enabled, Map<String, String>? configuredFlows}) {
  final handle = configuredFlows?[AdministrationFlowConfigKey.adminUserCredentialReset];
  return enabled && handle != null && handle.isNotEmpty ? handle : null;
}

/// The Credentials panel of the user details: one row per credential a reset link can be sent
/// for. Each send asks for confirmation first, since the current value stops working once the link
/// is sent. Identified `thunderid-admin-<block>-credentials`,
/// `thunderid-action-<block>-credential-reset-<name>` and `thunderid-admin-<block>-credentials-held`.
class AdminCredentialResetPanel extends StatefulWidget {
  final AdminContext ac;
  final String block;
  final String userName;
  final List<String> credentials;
  final bool isHeld;
  final bool isSending;
  final ValueChanged<String>? onSend;

  const AdminCredentialResetPanel({
    super.key,
    required this.ac,
    required this.block,
    required this.userName,
    required this.credentials,
    required this.isHeld,
    required this.isSending,
    required this.onSend,
  });

  @override
  State<AdminCredentialResetPanel> createState() => _AdminCredentialResetPanelState();
}

class _AdminCredentialResetPanelState extends State<AdminCredentialResetPanel> {
  String? _confirming;
  String? _sending;

  @override
  void didUpdateWidget(AdminCredentialResetPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A confirmation left open while the action was off must not come back by itself.
    if (widget.onSend == null) _confirming = null;
  }

  @override
  Widget build(BuildContext context) {
    final ac = widget.ac;
    final block = widget.block;
    final onSend = widget.onSend;
    final label = ac.t('admin.users.details.credentials.reset');
    final held = ac.t('admin.users.details.credentials.held');
    return Semantics(
      identifier: 'thunderid-admin-$block-credentials',
      child: AdminPanel(
        key: Key('thunderid-admin-$block-credentials'),
        ac: ac,
        title: ac.t('admin.users.details.credentials'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final name in widget.credentials)
              if (_confirming == name && onSend != null)
                _confirmRow(ac, name, onSend)
              else
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(name, style: TextStyle(color: ac.colors.textSecondary)),
                    Semantics(
                      value: widget.isHeld ? held : null,
                      child: AdminButton(
                        ac: ac,
                        label: label,
                        semanticLabel: '$label $name',
                        identifier: 'thunderid-action-$block-credential-reset-$name',
                        variant: AdminButtonVariant.text,
                        icon: Icons.send_outlined,
                        isLoading: widget.isSending && _sending == name,
                        onPressed: onSend == null ? null : () => setState(() => _confirming = name),
                      ),
                    ),
                  ],
                ),
            if (widget.isHeld)
              Semantics(
                identifier: 'thunderid-admin-$block-credentials-held',
                child: Padding(
                  key: Key('thunderid-admin-$block-credentials-held'),
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(held, style: TextStyle(color: ac.colors.textSecondary, fontSize: 12)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _confirmRow(AdminContext ac, String name, ValueChanged<String> onSend) {
    final action = 'thunderid-action-${widget.block}-credential-reset-$name';
    final text = ac.t(
      'admin.users.details.credentials.reset_confirm',
      {'name': widget.userName, 'credential': name},
    );
    return Semantics(
      container: true,
      label: text,
      liveRegion: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(text, style: TextStyle(color: ac.colors.text)),
          AdminButton(
            ac: ac,
            label: ac.t('admin.common.actions.cancel'),
            identifier: '$action-cancel',
            variant: AdminButtonVariant.text,
            onPressed: () => setState(() => _confirming = null),
          ),
          AdminButton(
            ac: ac,
            label: ac.t('admin.common.actions.confirm'),
            identifier: '$action-confirm',
            variant: AdminButtonVariant.danger,
            onPressed: () {
              setState(() {
                _confirming = null;
                _sending = name;
              });
              onSend(name);
            },
          ),
        ],
      ),
    );
  }
}
