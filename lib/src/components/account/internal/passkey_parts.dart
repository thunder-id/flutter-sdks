// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../models/passkey.dart';
import '../../management/internal/admin_context.dart';
import '../../management/internal/admin_inputs.dart';

// Package-internal (not exported): the pieces of the passkeys widget, the add panel's steps and a
// passkey's row.

/// The benefits listed when the user starts adding a passkey.
const List<String> passkeyBenefitKeys = ['user.passkeys.add.intro.no_password', 'user.passkeys.add.intro.phishing'];

/// A round, tinted icon at the start of a step or a row.
class PasskeyIcon extends StatelessWidget {
  final AdminContext ac;
  final IconData icon;
  final double size;

  const PasskeyIcon({super.key, required this.ac, this.icon = Icons.key_outlined, this.size = 40});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: ac.colors.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: Icon(icon, size: size / 2, color: ac.colors.primary),
        ),
      );
}

/// The frame of the add panel: a bordered box labelled "Add a passkey" for assistive technology.
class PasskeyPanel extends StatelessWidget {
  final AdminContext ac;
  final String block;
  final List<Widget> children;

  const PasskeyPanel({super.key, required this.ac, required this.block, required this.children});

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: 'thunderid-admin-$block-panel',
        container: true,
        label: ac.t('user.passkeys.add'),
        child: Container(
          key: Key('thunderid-admin-$block-panel'),
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ac.colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: ac.colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      );
}

/// A step heading.
class PasskeyStepHeading extends StatelessWidget {
  final AdminContext ac;
  final String text;

  const PasskeyStepHeading({super.key, required this.ac, required this.text});

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: ac.colors.text)),
      );
}

/// Muted body text of a step.
class PasskeyStepText extends StatelessWidget {
  final AdminContext ac;
  final String text;

  const PasskeyStepText({super.key, required this.ac, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(text, style: TextStyle(color: ac.colors.textSecondary)),
      );
}

/// The buttons at the end of a step, aligned to the end.
class PasskeyActions extends StatelessWidget {
  final List<Widget> children;

  const PasskeyActions({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: children),
      );
}

/// The first step of adding a passkey: what will happen and why it is worth it, with cancel and
/// continue.
class PasskeyIntroStep extends StatelessWidget {
  final AdminContext ac;
  final String block;
  final Widget? error;
  final VoidCallback onCancel;
  final VoidCallback? onContinue;

  const PasskeyIntroStep({
    super.key,
    required this.ac,
    required this.block,
    required this.error,
    required this.onCancel,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          PasskeyIcon(ac: ac),
          const SizedBox(height: 12),
          PasskeyStepHeading(ac: ac, text: ac.t('user.passkeys.add')),
          PasskeyStepText(ac: ac, text: ac.t('user.passkeys.add.intro.description')),
          const SizedBox(height: 8),
          for (final key in passkeyBenefitKeys)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(child: Icon(Icons.check, size: 18, color: ac.colors.primary)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(ac.t(key), style: TextStyle(color: ac.colors.text))),
                ],
              ),
            ),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: error),
          SizedBox(
            width: double.infinity,
            child: PasskeyActions(
              children: [
                AdminButton(
                  ac: ac,
                  label: ac.t('user.passkeys.cancel'),
                  identifier: 'thunderid-action-$block-cancel',
                  variant: AdminButtonVariant.outline,
                  onPressed: onCancel,
                ),
                AdminButton(
                  ac: ac,
                  label: ac.t('user.passkeys.add.continue'),
                  identifier: 'thunderid-action-$block-continue',
                  onPressed: onContinue,
                ),
              ],
            ),
          ),
        ],
      );
}

/// The step while the device creates the passkey.
class PasskeyWaitingStep extends StatelessWidget {
  final AdminContext ac;
  final String block;

  const PasskeyWaitingStep({super.key, required this.ac, required this.block});

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: 'thunderid-admin-$block-waiting',
        liveRegion: true,
        container: true,
        child: Padding(
          key: Key('thunderid-admin-$block-waiting'),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(strokeWidth: 3, color: ac.colors.primary),
              ),
              const SizedBox(height: 12),
              PasskeyStepHeading(ac: ac, text: ac.t('user.passkeys.add.waiting.heading')),
              PasskeyStepText(ac: ac, text: ac.t('user.passkeys.add.waiting.description')),
            ],
          ),
        ),
      );
}

/// The step after the device created the passkey: a name field, skip and save.
class PasskeyNameStep extends StatefulWidget {
  final AdminContext ac;
  final String block;
  final bool saving;
  final Widget? error;

  /// Called with the name typed, or an empty string to skip naming.
  final ValueChanged<String>? onSave;

  const PasskeyNameStep({
    super.key,
    required this.ac,
    required this.block,
    required this.saving,
    required this.error,
    required this.onSave,
  });

  @override
  State<PasskeyNameStep> createState() => _PasskeyNameStepState();
}

class _PasskeyNameStepState extends State<PasskeyNameStep> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final onSave = widget.onSave;
    if (onSave != null && _controller.text.trim().isNotEmpty) onSave(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final ac = widget.ac;
    final colors = ac.colors;
    final block = widget.block;
    final onSave = widget.onSave;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: color),
        );
    final fieldId = 'thunderid-action-$block-name';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            PasskeyIcon(ac: ac, icon: Icons.check, size: 28),
            const SizedBox(width: 8),
            Expanded(child: PasskeyStepHeading(ac: ac, text: ac.t('user.passkeys.add.created.heading'))),
          ],
        ),
        PasskeyStepText(ac: ac, text: ac.t('user.passkeys.add.created.description')),
        const SizedBox(height: 12),
        Semantics(
          identifier: fieldId,
          textField: true,
          child: TextField(
            key: Key(fieldId),
            controller: _controller,
            autofocus: true,
            enabled: !widget.saving,
            // The server checks the trimmed name, so spaces around it don't count toward the limit.
            maxLength: Passkey.nameMaxLength,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            inputFormatters: const [TrimmedLengthFormatter(Passkey.nameMaxLength)],
            buildCounter: (context, {required currentLength, required isFocused, maxLength}) => Text(
              '${_controller.text.trim().characters.length}/$maxLength',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            style: TextStyle(color: colors.text, fontSize: 15),
            decoration: InputDecoration(
              labelText: ac.t('user.passkeys.add.name.label'),
              hintText: ac.t('user.passkeys.add.name.placeholder'),
              labelStyle: TextStyle(color: colors.textSecondary),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              border: border(colors.border),
              enabledBorder: border(colors.border),
              focusedBorder: border(colors.primary),
            ),
          ),
        ),
        if (widget.error != null) Padding(padding: const EdgeInsets.only(top: 4), child: widget.error),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) => PasskeyActions(
            children: [
              AdminButton(
                ac: ac,
                label: ac.t('user.passkeys.add.skip'),
                identifier: 'thunderid-action-$block-skip',
                variant: AdminButtonVariant.outline,
                onPressed: widget.saving || onSave == null ? null : () => onSave(''),
              ),
              AdminButton(
                ac: ac,
                label: ac.t('user.passkeys.add.save'),
                identifier: 'thunderid-action-$block-save',
                isLoading: widget.saving,
                onPressed: widget.saving || onSave == null || value.text.trim().isEmpty ? null : _save,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Keeps a text at most [maxLength] characters once trimmed, cutting what goes past it, so leading
/// and trailing spaces don't count toward the limit.
class TrimmedLengthFormatter extends TextInputFormatter {
  final int maxLength;

  const TrimmedLengthFormatter(this.maxLength);

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final trimmed = text.trim();
    if (trimmed.characters.length <= maxLength) return newValue;
    final limited = text.substring(0, text.indexOf(trimmed)) + trimmed.characters.take(maxLength).toString();
    return TextEditingValue(text: limited, selection: TextSelection.collapsed(offset: limited.length));
  }
}

/// The confirmation inside a passkey's row: what removing it means, a stronger warning when it is
/// the last one, and cancel and remove.
class PasskeyRemoveConfirm extends StatelessWidget {
  final AdminContext ac;
  final String identifier;
  final String displayName;
  final bool isLast;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const PasskeyRemoveConfirm({
    super.key,
    required this.ac,
    required this.identifier,
    required this.displayName,
    required this.isLast,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ac.colors;
    return Semantics(
      container: true,
      liveRegion: true,
      label: ac.t('user.passkeys.remove.confirm.heading'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(52, 0, 0, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ac.t('user.passkeys.remove.confirm.description', {'name': displayName}),
              style: TextStyle(color: colors.textSecondary),
            ),
            if (isLast)
              Container(
                key: Key('$identifier-last-warning'),
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: colors.errorBackground,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.error.withValues(alpha: 0.4)),
                ),
                child: Text(ac.t('user.passkeys.remove.confirm.last'), style: TextStyle(color: colors.error)),
              ),
            PasskeyActions(
              children: [
                AdminButton(
                  ac: ac,
                  label: ac.t('user.passkeys.cancel'),
                  identifier: '$identifier-cancel',
                  variant: AdminButtonVariant.outline,
                  onPressed: onCancel,
                ),
                AdminButton(
                  ac: ac,
                  label: ac.t('user.passkeys.remove'),
                  identifier: '$identifier-confirm',
                  variant: AdminButtonVariant.dangerOutline,
                  onPressed: onConfirm,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One passkey: its name, and, when removing is offered, a remove button that opens a confirmation
/// in the row.
class PasskeyRow extends StatelessWidget {
  final AdminContext ac;
  final String block;
  final Passkey passkey;
  final String displayName;
  final bool isLast;
  final bool confirming;
  final bool removing;

  /// Whether the remove button is disabled, such as while another action runs.
  final bool locked;
  final VoidCallback? onAskRemove;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const PasskeyRow({
    super.key,
    required this.ac,
    required this.block,
    required this.passkey,
    required this.displayName,
    required this.isLast,
    required this.confirming,
    required this.removing,
    required this.locked,
    required this.onAskRemove,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final colors = ac.colors;
    final rowId = 'thunderid-admin-$block-row-${passkey.id}';
    final removeId = 'thunderid-action-$block-remove-${passkey.id}';
    final askRemove = onAskRemove;
    final removeLabel = ac.t('user.passkeys.remove');
    return DecoratedBox(
      key: Key(rowId),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.border))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            identifier: rowId,
            container: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  PasskeyIcon(ac: ac),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      displayName,
                      style: TextStyle(fontWeight: FontWeight.w500, color: colors.text, fontSize: 15),
                    ),
                  ),
                  if (askRemove != null && !confirming)
                    Semantics(
                      identifier: removeId,
                      button: true,
                      label: '$removeLabel $displayName',
                      // The child's own semantics are excluded, so the tap action is declared here.
                      enabled: !locked && !removing,
                      onTap: locked || removing ? null : askRemove,
                      excludeSemantics: true,
                      child: removing
                          ? SizedBox(
                              key: Key(removeId),
                              width: 44,
                              height: 44,
                              child: Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.error),
                                ),
                              ),
                            )
                          : IconButton(
                              key: Key(removeId),
                              tooltip: removeLabel,
                              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                              icon: const Icon(Icons.delete_outline),
                              color: colors.error,
                              disabledColor: colors.error.withValues(alpha: 0.4),
                              onPressed: locked ? null : askRemove,
                            ),
                    ),
                ],
              ),
            ),
          ),
          if (confirming)
            PasskeyRemoveConfirm(
              ac: ac,
              identifier: removeId,
              displayName: displayName,
              isLast: isLast,
              onCancel: onCancel,
              onConfirm: onConfirm,
            ),
        ],
      ),
    );
  }
}

/// A notice in the card, such as a success or why adding is off.
class PasskeyMessage extends StatelessWidget {
  final AdminContext ac;
  final String message;
  final String identifier;

  const PasskeyMessage({super.key, required this.ac, required this.message, required this.identifier});

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: identifier,
        liveRegion: true,
        child: Container(
          key: Key(identifier),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: ac.colors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: ac.colors.primary.withValues(alpha: 0.4)),
          ),
          child: Text(message, style: TextStyle(color: ac.colors.text)),
        ),
      );
}
