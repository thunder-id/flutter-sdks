// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../../account/passkey_errors.dart';
import '../../models/passkey.dart';
import '../../models/preferences.dart';
import '../../state/management_resources.dart';
import '../../state/passkey_resources.dart';
import '../../state/resource_notifiers.dart';
import '../admin/admin_render_state.dart';
import '../admin/internal/admin_connected.dart';
import '../admin/internal/admin_context.dart';
import '../admin/internal/admin_inputs.dart';
import '../admin/internal/admin_parts.dart';
import 'internal/passkey_parts.dart';

/// What [BasePasskeys] hands its `builder`, so the passkeys can be shown with any UI. Removing
/// through [onRemove] does not ask for confirmation, so a custom UI should.
class PasskeysState {
  final List<Passkey> passkeys;
  final bool isLoading;

  /// A translated message, or `null` when there is nothing to report.
  final String? error;

  /// A translated message once an add or remove succeeded, or `null`.
  final String? success;

  /// Whether this device can create passkeys.
  final bool isSupported;

  /// Whether the device is creating a passkey.
  final bool isAdding;

  /// Whether the device has created a passkey that is waiting for [onSave].
  final bool isNaming;

  /// Whether the created passkey is being saved.
  final bool isSaving;

  /// The passkey whose removal is in flight.
  final String? removingPasskeyId;

  /// The longest name the server accepts, for a custom name field.
  final int nameMaxLength;

  /// The name to show for a passkey: its own, or a translated "Passkey" when it has none.
  final String Function(Passkey passkey) displayName;

  /// Asks the device to create a passkey. `null` when adding is not offered, or the device
  /// cannot create passkeys.
  final VoidCallback? onAdd;

  /// Saves the passkey the device created. The name is trimmed, and an empty one saves the passkey
  /// without a name. `null` when adding is not offered.
  final ValueChanged<String>? onSave;

  /// Removes a passkey. `null` when removing is not offered. Ask for confirmation first.
  final ValueChanged<String>? onRemove;

  const PasskeysState({
    required this.passkeys,
    required this.isLoading,
    required this.error,
    required this.success,
    required this.isSupported,
    required this.isAdding,
    required this.isNaming,
    required this.isSaving,
    required this.removingPasskeyId,
    required this.nameMaxLength,
    required this.displayName,
    required this.onAdd,
    required this.onSave,
    required this.onRemove,
  });
}

/// The signed-in user's passkeys, rendered from the data it is given, in a card. Adding one walks
/// through a panel in the card: an introduction, a wait while the device creates the passkey, and
/// a step to name it. Removing one asks for confirmation in the passkey's row, with a warning when
/// it is the last one.
///
/// Holds no SDK state and makes no requests: it reports an add through [onAdd] and [onSave], and a
/// confirmed remove through [onRemove]. [Passkeys] loads the data and runs the actions for you.
class BasePasskeys extends StatefulWidget {
  final List<Passkey> passkeys;
  final bool isLoading;

  /// An already-translated error, such as a failed load, add or remove. It shows in the add panel
  /// while that is open, and above the list otherwise. Never pass the server's text here.
  final String? error;

  /// An already-translated message once an add or remove succeeded. A new message closes the add
  /// panel.
  final String? success;

  /// Whether this device can create passkeys. When `false`, adding is turned off with an
  /// explanation.
  final bool isSupported;

  /// Whether the device is creating a passkey.
  final bool isAdding;

  /// Whether the device has created a passkey that is waiting for a name.
  final bool isNaming;

  /// Whether the created passkey is being saved.
  final bool isSaving;

  /// The passkey whose removal is in flight.
  final String? removingPasskeyId;

  /// Called once the user continues past the introduction, to have the device create a passkey.
  /// The add button shows only when this is set.
  final VoidCallback? onAdd;

  /// Called with the name the user typed, or an empty string when they skip naming, to save the
  /// passkey the device created.
  final ValueChanged<String>? onSave;

  /// Called with a passkey's ID once the user confirms removing it. The remove buttons show only
  /// when this is set.
  final ValueChanged<String>? onRemove;

  /// Overrides the "Passkeys" heading. Pass an empty string to omit it.
  final String? title;

  /// Overrides the description under the heading. Pass an empty string to omit it.
  final String? description;

  /// Whether to wrap the passkeys in a bordered card.
  final bool cardLayout;
  final ThunderIDPreferences? preferences;

  /// Builds custom UI in place of the default card, from the passkeys, the loading, error and
  /// success state, and the add, save and remove actions the app allowed.
  final AdminWidgetBuilder<PasskeysState>? builder;

  const BasePasskeys({
    super.key,
    this.passkeys = const [],
    this.isLoading = false,
    this.error,
    this.success,
    this.isSupported = true,
    this.isAdding = false,
    this.isNaming = false,
    this.isSaving = false,
    this.removingPasskeyId,
    this.onAdd,
    this.onSave,
    this.onRemove,
    this.title,
    this.description,
    this.cardLayout = true,
    this.preferences,
    this.builder,
  });

  @override
  State<BasePasskeys> createState() => _BasePasskeysState();
}

class _BasePasskeysState extends State<BasePasskeys> {
  static const String _block = 'passkeys';

  /// Whether the user opened the add panel. It also stays open while the device or the server is
  /// working, so the flow can't be lost.
  bool _addOpen = false;

  /// The passkey whose removal awaits confirmation.
  String? _confirming;

  @override
  void didUpdateWidget(BasePasskeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new success message means the add or remove went through, so the add panel closes.
    if (widget.success != oldWidget.success && widget.success != null) _addOpen = false;
    // Adding or removing that is no longer offered, such as after a sign-out, can't stay open.
    if (widget.onAdd == null) _addOpen = false;
    if (widget.onRemove == null) _confirming = null;
    // A passkey that is gone can no longer be removed.
    final confirming = _confirming;
    if (confirming != null && !widget.passkeys.any((passkey) => passkey.id == confirming)) _confirming = null;
  }

  @override
  Widget build(BuildContext context) {
    final ac = AdminContext.of(context, widget.preferences);
    String displayName(Passkey passkey) {
      final name = passkey.name;
      return name == null || name.isEmpty ? ac.t('user.passkeys.unnamed') : name;
    }

    final builder = widget.builder;
    if (builder != null) {
      return builder(
        context,
        PasskeysState(
          passkeys: widget.passkeys,
          isLoading: widget.isLoading,
          error: widget.error,
          success: widget.success,
          isSupported: widget.isSupported,
          isAdding: widget.isAdding,
          isNaming: widget.isNaming,
          isSaving: widget.isSaving,
          removingPasskeyId: widget.removingPasskeyId,
          nameMaxLength: Passkey.nameMaxLength,
          displayName: displayName,
          onAdd: widget.isSupported ? widget.onAdd : null,
          onSave: widget.onSave,
          onRemove: widget.onRemove,
        ),
      );
    }

    final panelOpen = _addOpen || widget.isAdding || widget.isNaming || widget.isSaving;
    final busy = widget.isAdding || widget.isNaming || widget.isSaving || widget.removingPasskeyId != null;
    final error = widget.error;
    final errorView = error == null ? null : AdminAlert(ac: ac, message: error, block: _block);
    final onRemove = widget.onRemove;
    final success = widget.success;

    final section = AdminSection(
      ac: ac,
      block: _block,
      title: widget.title ?? ac.t('user.passkeys.heading'),
      description: widget.description ?? ac.t('user.passkeys.description'),
      children: [
        if (!panelOpen && errorView != null) errorView,
        if (success != null) PasskeyMessage(ac: ac, message: success, identifier: 'thunderid-admin-$_block-success'),
        if (widget.isLoading && widget.passkeys.isEmpty) AdminLoading(ac: ac),
        if (!widget.isLoading && widget.passkeys.isEmpty) AdminMuted(ac: ac, text: ac.t('user.passkeys.empty')),
        for (final passkey in widget.passkeys)
          PasskeyRow(
            key: ValueKey(passkey.id),
            ac: ac,
            block: _block,
            passkey: passkey,
            displayName: displayName(passkey),
            isLast: widget.passkeys.length == 1,
            confirming: _confirming == passkey.id,
            removing: widget.removingPasskeyId == passkey.id,
            locked: busy || panelOpen || _confirming != null,
            onAskRemove: onRemove == null ? null : () => setState(() => _confirming = passkey.id),
            onCancel: () => setState(() => _confirming = null),
            onConfirm: () {
              setState(() => _confirming = null);
              onRemove?.call(passkey.id);
            },
          ),
        ..._buildAdd(ac, panelOpen: panelOpen, busy: busy, errorView: errorView),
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

  List<Widget> _buildAdd(AdminContext ac, {required bool panelOpen, required bool busy, required Widget? errorView}) {
    final onAdd = widget.onAdd;
    if (onAdd == null) return const [];
    if (!widget.isSupported) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PasskeyMessage(
            ac: ac,
            message: ac.t('user.passkeys.error.unsupported'),
            identifier: 'thunderid-admin-$_block-unsupported',
          ),
        ),
      ];
    }
    if (panelOpen) {
      final Widget step;
      if (widget.isNaming || widget.isSaving) {
        step = PasskeyNameStep(
          ac: ac,
          block: _block,
          saving: widget.isSaving,
          error: errorView,
          onSave: widget.onSave,
        );
      } else if (widget.isAdding) {
        step = PasskeyWaitingStep(ac: ac, block: _block);
      } else {
        step = PasskeyIntroStep(
          ac: ac,
          block: _block,
          error: errorView,
          onCancel: () => setState(() => _addOpen = false),
          onContinue: onAdd,
        );
      }
      return [
        PasskeyPanel(ac: ac, block: _block, children: [step]),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AdminButton(
            ac: ac,
            label: ac.t('user.passkeys.add'),
            identifier: 'thunderid-action-$_block-add',
            variant: AdminButtonVariant.outline,
            icon: Icons.add,
            onPressed: busy || _confirming != null ? null : () => setState(() => _addOpen = true),
          ),
        ),
      ),
    ];
  }
}

/// Whether the platform this app runs on can create passkeys through this SDK: iOS and Android.
bool get _platformSupportsPasskeys =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

/// How long a success message, or an error from adding or removing a passkey, stays before it
/// clears.
const Duration _messageTimeout = Duration(seconds: 5);

/// The signed-in user's passkeys, which they can add to and remove from.
///
/// It lists the passkeys at `GET /users/me/passkeys`. Adding one starts at
/// `POST /users/me/passkeys/register/start`, has the device create the passkey through the
/// platform's passkey prompt (the same one passkey sign-in uses), and saves it with the name the
/// user gives it at `POST /users/me/passkeys/register/finish`. Removing one, after a confirmation,
/// calls `DELETE /users/me/passkeys/{id}`. Every request carries the signed-in user's token.
///
/// Adding and removing are off by default, which leaves the list read-only: set [editable] to
/// offer them, in the built-in UI and to a [builder] alike. While no one is signed in it shows no
/// passkeys and offers neither, and a sign-out or a change of user drops what was loaded, a
/// passkey waiting for its name included.
class Passkeys extends StatefulWidget {
  /// The relying party to create passkeys for. When omitted, the server uses the passkey relying
  /// party ID of the application the token was issued to.
  final String? relyingPartyId;

  /// Whether the user can add and remove passkeys. Off by default.
  final bool editable;

  /// Called with the new passkey once it has been added.
  final ValueChanged<Passkey>? onAdded;

  /// Called with a passkey's ID once it has been removed.
  final ValueChanged<String>? onRemoved;
  final String? title;
  final String? description;

  /// Whether to wrap the passkeys in a bordered card.
  final bool cardLayout;
  final ThunderIDPreferences? preferences;

  /// Builds custom UI in place of the default card. See [BasePasskeys.builder].
  final AdminWidgetBuilder<PasskeysState>? builder;

  const Passkeys({
    super.key,
    this.relyingPartyId,
    this.editable = false,
    this.onAdded,
    this.onRemoved,
    this.title,
    this.description,
    this.cardLayout = true,
    this.preferences,
    this.builder,
  });

  @override
  State<Passkeys> createState() => _PasskeysState();
}

class _PasskeysState extends AdminConnectedState<Passkeys> {
  ResourceQuery<PasskeyListResponse>? _passkeys;
  ResourceMutation<void, PendingPasskeyRegistration>? _create;
  ResourceMutation<SaveMePasskeyVariables, Passkey>? _save;
  ResourceMutation<String, void>? _remove;

  /// The passkey the device created, until it is saved or saving it fails.
  PendingPasskeyRegistration? _pending;
  String? _removingPasskeyId;
  String? _actionErrorKey;
  String? _successKey;
  Timer? _actionErrorTimer;
  Timer? _successTimer;

  @override
  void bind(ManagementResources resources) {
    final thunder = this.thunder!;
    final passkeys = thunder.passkeyResources;
    // No one's passkeys to load while signed out. A sign-in starts the provider's resources over,
    // which binds again.
    _passkeys = thunder.isSignedIn ? own(passkeys.mePasskeysQuery()) : null;
    _create = own(passkeys.createMePasskeyMutation(relyingPartyId: widget.relyingPartyId));
    _save = own(passkeys.saveMePasskeyMutation());
    _remove = own(passkeys.deleteMePasskeyMutation());
    // Whatever was in progress belongs to the previous binding, such as the previous user's session.
    _pending = null;
    _removingPasskeyId = null;
    _setActionError(null);
    _setSuccess(null);
  }

  @override
  void didUpdateWidget(Passkeys oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.relyingPartyId != widget.relyingPartyId) rebind();
  }

  @override
  void dispose() {
    _actionErrorTimer?.cancel();
    _successTimer?.cancel();
    super.dispose();
  }

  void _setActionError(String? key) {
    _actionErrorTimer?.cancel();
    _actionErrorKey = key;
    if (key != null) {
      _actionErrorTimer = Timer(_messageTimeout, () {
        if (mounted) setState(() => _actionErrorKey = null);
      });
    }
  }

  void _setSuccess(String? key) {
    _successTimer?.cancel();
    _successKey = key;
    if (key != null) {
      _successTimer = Timer(_messageTimeout, () {
        if (mounted) setState(() => _successKey = null);
      });
    }
  }

  Future<void> _add() async {
    final create = _create;
    if (create == null || create.isLoading) return;
    setState(() {
      _setActionError(null);
      _setSuccess(null);
    });
    try {
      final pending = await create.mutateAsync(null);
      if (mounted && identical(create, _create)) setState(() => _pending = pending);
    } catch (error) {
      if (mounted && identical(create, _create)) {
        setState(() => _setActionError(resolvePasskeyErrorKey(error, 'user.passkeys.error.add')));
      }
    }
  }

  Future<void> _saveName(String name) async {
    final save = _save;
    final pending = _pending;
    if (save == null || pending == null || save.isLoading) return;
    setState(() => _setActionError(null));
    try {
      final passkey = await save.mutateAsync((registration: pending, name: name));
      // A save from a previous binding, such as before the relying party changed, must not touch
      // the passkey being added now.
      if (!mounted || !identical(save, _save)) return;
      setState(() {
        _pending = null;
        _setSuccess('user.passkeys.add.success');
      });
      widget.onAdded?.call(passkey);
    } catch (error) {
      // The registration can't be finished once it fails, so drop it and show the error.
      if (!mounted || !identical(save, _save)) return;
      setState(() {
        _pending = null;
        _setActionError(resolvePasskeyErrorKey(error, 'user.passkeys.error.add'));
      });
    }
  }

  Future<void> _removePasskey(String passkeyId) async {
    final remove = _remove;
    if (remove == null || _removingPasskeyId != null) return;
    setState(() {
      _setActionError(null);
      _setSuccess(null);
      _removingPasskeyId = passkeyId;
    });
    try {
      await remove.mutateAsync(passkeyId);
      if (!mounted || !identical(remove, _remove)) return;
      setState(() => _setSuccess('user.passkeys.remove.success'));
      widget.onRemoved?.call(passkeyId);
    } catch (error) {
      if (mounted && identical(remove, _remove)) {
        setState(() => _setActionError(resolvePasskeyErrorKey(error, 'user.passkeys.error.remove')));
      }
    } finally {
      if (mounted && identical(remove, _remove)) setState(() => _removingPasskeyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ac = AdminContext.of(context, widget.preferences);
    final thunder = this.thunder;
    // Nothing belongs to anyone while no one is signed in, so nothing shows and nothing can change.
    if (thunder != null && thunder.initialized && !thunder.isSignedIn) {
      return BasePasskeys(
        isSupported: _platformSupportsPasskeys,
        title: widget.title,
        description: widget.description,
        cardLayout: widget.cardLayout,
        preferences: widget.preferences,
        builder: widget.builder,
      );
    }
    final query = _passkeys;
    final save = _save;
    var errorKey = _actionErrorKey;
    if (errorKey == null && providerFailed) errorKey = 'user.passkeys.error.load';
    if (errorKey == null && query?.error != null) {
      errorKey = resolvePasskeyErrorKey(query?.error, 'user.passkeys.error.load');
    }
    final successKey = _successKey;
    final ready = widget.editable && _create != null;
    return BasePasskeys(
      passkeys: query?.data?.passkeys ?? const [],
      isLoading: query?.isLoading ?? !providerFailed,
      error: errorKey == null ? null : ac.t(errorKey),
      success: successKey == null ? null : ac.t(successKey),
      isSupported: _platformSupportsPasskeys,
      isAdding: _create?.isLoading ?? false,
      isNaming: _pending != null && !(save?.isLoading ?? false),
      isSaving: save?.isLoading ?? false,
      removingPasskeyId: _removingPasskeyId,
      onAdd: ready ? () => unawaited(_add()) : null,
      onSave: ready ? (name) => unawaited(_saveName(name)) : null,
      onRemove: ready ? (passkeyId) => unawaited(_removePasskey(passkeyId)) : null,
      title: widget.title,
      description: widget.description,
      cardLayout: widget.cardLayout,
      preferences: widget.preferences,
      builder: widget.builder,
    );
  }
}
