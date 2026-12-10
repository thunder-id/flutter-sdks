// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

import 'stories.dart';

/// Sample passkeys for the sample stories: a named one and an unnamed one.
const List<Passkey> _samplePasskeys = [
  Passkey(id: 'cred-phone', name: 'Work phone'),
  Passkey(id: 'cred-laptop'),
];

ThunderIDPreferences _prefs(StoryContext s) =>
    ThunderIDPreferences(theme: ThemePreferences(mode: s.dark ? 'dark' : 'light'));

Widget _hint(String text) => Padding(
      padding: const EdgeInsets.all(12),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
    );

final List<ComponentDef> passkeyComponentDefs = [
  ComponentDef(
    id: 'passkeys',
    name: 'Passkeys',
    category: 'Presentation',
    defaults: const {'cardLayout': true, 'editable': true, 'supported': true, 'state': 'data', 'relyingPartyId': ''},
    controls: const [
      ControlDef.toggle('cardLayout'),
      ControlDef.toggle('editable'),
      ControlDef.text('relyingPartyId'),
    ],
    stories: const [
      StoryDef(
        'base',
        'Sample',
        controls: [
          ControlDef.toggle('cardLayout'),
          ControlDef.toggle('editable'),
          ControlDef.toggle('supported'),
          ControlDef.choice('state', ['data', 'loading', 'empty', 'error', 'adding', 'naming', 'saving', 'success']),
        ],
      ),
      StoryDef('connected', 'Signed-in user'),
      StoryDef('custom', 'Custom rendering'),
    ],
    build: (context, s) {
      if (s.story == 'connected') {
        if (!ThunderIDProvider.of(context).isSignedIn) {
          return _hint("Sign in to show the signed-in user's own passkeys.");
        }
        final relyingPartyId = s.text('relyingPartyId');
        return Passkeys(
          key: ValueKey('passkeys/$relyingPartyId'),
          relyingPartyId: relyingPartyId.isEmpty ? null : relyingPartyId,
          editable: s.flag('editable'),
          cardLayout: s.flag('cardLayout'),
          onAdded: (passkey) => s.emit('onAdded(${passkey.name ?? passkey.id})'),
          onRemoved: (id) => s.emit('onRemoved($id)'),
          preferences: _prefs(s),
        );
      }
      if (s.story == 'custom') {
        final editable = s.flag('editable');
        return BasePasskeys(
          passkeys: _samplePasskeys,
          onAdd: editable ? () => s.emit('onAdd') : null,
          onSave: editable ? (name) => s.emit('onSave($name)') : null,
          onRemove: editable ? (id) => s.emit('onRemove($id)') : null,
          builder: (context, state) => _CustomPasskeys(state: state),
        );
      }
      final state = s.text('state');
      final editable = s.flag('editable');
      return BasePasskeys(
        passkeys: state == 'loading' || state == 'empty' ? const [] : _samplePasskeys,
        isLoading: state == 'loading',
        error: state == 'error' ? 'Couldn’t load your passkeys. Please try again.' : null,
        success: state == 'success' ? 'Passkey added.' : null,
        isSupported: s.flag('supported'),
        isAdding: state == 'adding',
        isNaming: state == 'naming',
        isSaving: state == 'saving',
        cardLayout: s.flag('cardLayout'),
        onAdd: editable ? () => s.emit('onAdd') : null,
        onSave: editable ? (name) => s.emit('onSave($name)') : null,
        onRemove: editable ? (id) => s.emit('onRemove($id)') : null,
        preferences: _prefs(s),
      );
    },
    code: (s) {
      if (s.story == 'base') {
        return 'BasePasskeys(\n'
            '  passkeys: passkeys,\n'
            '${s.flag('cardLayout') ? '' : '  cardLayout: false,\n'}'
            '${s.flag('supported') ? '' : '  isSupported: false,\n'}'
            '${s.flag('editable') ? '  onAdd: () {},\n  onSave: (name) {},\n  onRemove: (id) {},\n' : ''}'
            ')';
      }
      final relyingPartyId = s.text('relyingPartyId');
      final call = 'Passkeys(\n'
          '${relyingPartyId.isEmpty ? '' : '  relyingPartyId: ${lit(relyingPartyId)},\n'}'
          '${s.flag('editable') ? '  editable: true,\n' : ''}'
          '${s.flag('cardLayout') ? '' : '  cardLayout: false,\n'}';
      return s.story == 'custom'
          ? '// _name is a TextEditingController your State owns and disposes.\n'
              '$call  builder: (context, passkeys) => Column(\n'
              '    children: [\n'
              '      for (final passkey in passkeys.passkeys)\n'
              '        ListTile(\n'
              '          title: Text(passkeys.displayName(passkey)),\n'
              '          // onRemove asks for confirmation; the passkey goes only through onConfirmRemove.\n'
              '          subtitle: passkeys.confirmingPasskeyId == passkey.id\n'
              "              ? Text(passkeys.confirmingIsLast ? 'This is your last passkey.' : 'Remove it?')\n"
              '              : null,\n'
              '          trailing: passkeys.confirmingPasskeyId == passkey.id\n'
              '              ? Wrap(children: [\n'
              "                  TextButton(onPressed: passkeys.onCancelRemove, child: const Text('Cancel')),\n"
              "                  TextButton(onPressed: passkeys.onConfirmRemove, child: const Text('Remove')),\n"
              '                ])\n'
              '              : passkeys.onRemove == null\n'
              '                  ? null\n'
              '                  : IconButton(\n'
              '                      icon: const Icon(Icons.delete_outline),\n'
              '                      onPressed: () => passkeys.onRemove!(passkey.id),\n'
              '                    ),\n'
              '        ),\n'
              '      // The device created a passkey: name it, or skip, to save it.\n'
              '      if (passkeys.isNaming) ...[\n'
              '        TextField(\n'
              '          controller: _name,\n'
              '          maxLength: passkeys.nameMaxLength,\n'
              "          decoration: const InputDecoration(labelText: 'Passkey name'),\n"
              '        ),\n'
              '        Row(\n'
              '          children: [\n'
              "            TextButton(onPressed: () => passkeys.onSave?.call(''), child: const Text('Skip')),\n"
              "            FilledButton(onPressed: () => passkeys.onSave?.call(_name.text), child: const Text('Save')),\n"
              '          ],\n'
              '        ),\n'
              '      ] else if (passkeys.onAdd != null)\n'
              "        TextButton(onPressed: passkeys.onAdd, child: const Text('Add')),\n"
              '    ],\n'
              '  ),\n'
              ')'
          : '$call  onAdded: (passkey) {},\n  onRemoved: (id) {},\n)';
    },
  ),
];

/// The custom rendering story: the passkeys as Material list tiles, the component's removal
/// confirmation drawn in the passkey's tile, and a dialog that asks for the new passkey's name.
class _CustomPasskeys extends StatelessWidget {
  final PasskeysState state;

  const _CustomPasskeys({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final add = state.onAdd;
    final remove = state.onRemove;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final passkey in state.passkeys)
            ListTile(
              leading: Icon(Icons.key, color: scheme.primary),
              title: Text(state.displayName(passkey), style: TextStyle(color: scheme.onSurface)),
              // The component holds the confirmation: onRemove asks for it, and the passkey is
              // removed only through onConfirmRemove.
              subtitle: state.confirmingPasskeyId == passkey.id
                  ? Text(
                      state.confirmingIsLast
                          ? 'This is your last passkey. You will need another way to sign in.'
                          : 'Remove this passkey?',
                      style: TextStyle(color: scheme.error),
                    )
                  : null,
              trailing: state.confirmingPasskeyId == passkey.id
                  ? Wrap(
                      children: [
                        TextButton(onPressed: state.onCancelRemove, child: const Text('Cancel')),
                        TextButton(onPressed: state.onConfirmRemove, child: const Text('Remove')),
                      ],
                    )
                  : remove == null
                      ? null
                      : IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: state.confirmingPasskeyId == null ? () => remove(passkey.id) : null,
                        ),
            ),
          if (add != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add a passkey'),
                  onPressed: () async {
                    add();
                    final name = await _askName(context, state.nameMaxLength);
                    if (name != null) state.onSave?.call(name);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<String?> _askName(BuildContext context, int maxLength) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Name your passkey'),
      content: TextField(controller: controller, maxLength: maxLength, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Skip')),
        TextButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
      ],
    ),
  ).whenComplete(controller.dispose);
}
