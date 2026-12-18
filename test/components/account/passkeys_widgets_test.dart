// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const List<Passkey> _passkeys = [
  Passkey(id: 'cred-1', name: 'Work phone'),
  Passkey(id: 'cred-2'),
];

Widget _bare(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

Finder _key(String key) => find.byKey(Key(key));

const String _add = 'thunderid-action-passkeys-add';
const String _continue = 'thunderid-action-passkeys-continue';
const String _cancel = 'thunderid-action-passkeys-cancel';
const String _name = 'thunderid-action-passkeys-name';
const String _save = 'thunderid-action-passkeys-save';
const String _skip = 'thunderid-action-passkeys-skip';
const String _error = 'thunderid-admin-passkeys-error';
const String _panel = 'thunderid-admin-passkeys-panel';

String _remove(String id) => 'thunderid-action-passkeys-remove-$id';

/// A client that reports sign-in running on a backend, without a backend to talk to.
class _BackendModeClient extends ThunderIDClient {
  @override
  bool isBackendMode() => true;
}

bool _enabled(WidgetTester tester, String key) => tester.widget<TextButton>(_key(key)).onPressed != null;

void main() {
  group('BasePasskeys', () {
    testWidgets('lists the passkeys in a card, an unnamed one as "Passkey"', (tester) async {
      await tester.pumpWidget(_bare(const BasePasskeys(passkeys: _passkeys)));

      expect(find.text('Passkeys'), findsOneWidget);
      expect(find.text('Sign in with your fingerprint, face or screen lock instead of a password.'), findsOneWidget);
      expect(find.text('Work phone'), findsOneWidget);
      expect(find.text('Passkey'), findsOneWidget);
      expect(_key('thunderid-admin-passkeys-card'), findsOneWidget);
    });

    testWidgets('offers no add or remove unless the app allows it', (tester) async {
      await tester.pumpWidget(_bare(const BasePasskeys(passkeys: _passkeys)));

      expect(_key(_add), findsNothing);
      expect(_key(_remove('cred-1')), findsNothing);
    });

    testWidgets('opens the add panel with an introduction, and cancels it', (tester) async {
      var added = 0;
      await tester.pumpWidget(_bare(BasePasskeys(passkeys: _passkeys, onAdd: () => added++)));

      await tester.tap(_key(_add));
      await tester.pump();
      expect(_key(_panel), findsOneWidget);
      expect(find.text('No password to remember or type'), findsOneWidget);
      expect(_key(_add), findsNothing);

      await tester.tap(_key(_cancel));
      await tester.pump();
      expect(_key(_panel), findsNothing);
      expect(added, 0);

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pump();
      expect(added, 1);
    });

    testWidgets('waits while the device creates the passkey', (tester) async {
      await tester.pumpWidget(_bare(BasePasskeys(passkeys: _passkeys, isAdding: true, onAdd: () {})));

      expect(_key('thunderid-admin-passkeys-waiting'), findsOneWidget);
      expect(find.text('Waiting for your device'), findsOneWidget);
    });

    testWidgets('names the created passkey: save needs a name, skip saves none', (tester) async {
      final saved = <String>[];
      await tester.pumpWidget(_bare(BasePasskeys(isNaming: true, onAdd: () {}, onSave: saved.add)));

      expect(find.text('Passkey created'), findsOneWidget);
      expect(_enabled(tester, _save), isFalse);

      await tester.enterText(_key(_name), '   ');
      await tester.pump();
      expect(_enabled(tester, _save), isFalse);

      await tester.enterText(_key(_name), 'Work laptop');
      await tester.pump();
      await tester.tap(_key(_save));
      await tester.pump();
      expect(saved, ['Work laptop']);

      await tester.tap(_key(_skip));
      await tester.pump();
      expect(saved, ['Work laptop', '']);
    });

    testWidgets('hands the app a trimmed name, and keeps Save off without onSave', (tester) async {
      final saved = <String>[];
      await tester.pumpWidget(_bare(BasePasskeys(isNaming: true, onAdd: () {}, onSave: saved.add)));
      await tester.enterText(_key(_name), '  Tablet  ');
      await tester.pump();
      await tester.tap(_key(_save));
      await tester.pump();
      expect(saved, ['Tablet']);

      await tester.pumpWidget(_bare(BasePasskeys(isNaming: true, onAdd: () {})));
      await tester.enterText(_key(_name), 'Tablet');
      await tester.pump();
      expect(_enabled(tester, _save), isFalse);
      expect(_enabled(tester, _skip), isFalse);
    });

    testWidgets('counts the name toward its limit once trimmed', (tester) async {
      final saved = <String>[];
      await tester.pumpWidget(_bare(BasePasskeys(isNaming: true, onAdd: () {}, onSave: saved.add)));

      await tester.enterText(_key(_name), ' ${'x' * 64} ');
      await tester.pump();
      expect(tester.widget<TextField>(_key(_name)).controller!.text, ' ${'x' * 64} ');
      expect(find.text('64/64'), findsOneWidget);
      await tester.tap(_key(_save));
      await tester.pump();
      expect(saved, ['x' * 64]);

      await tester.enterText(_key(_name), ' ${'y' * 70}');
      await tester.pump();
      expect(tester.widget<TextField>(_key(_name)).controller!.text, ' ${'y' * 64}');
    });

    testWidgets('takes a name of at most 64 characters', (tester) async {
      await tester.pumpWidget(_bare(BasePasskeys(isNaming: true, onAdd: () {}, onSave: (_) {})));

      await tester.enterText(_key(_name), 'x' * 80);
      await tester.pump();

      expect(tester.widget<TextField>(_key(_name)).controller!.text.length, Passkey.nameMaxLength);
    });

    testWidgets('disables the name step while saving', (tester) async {
      await tester.pumpWidget(_bare(BasePasskeys(isSaving: true, onAdd: () {}, onSave: (_) {})));

      expect(tester.widget<TextField>(_key(_name)).enabled, isFalse);
      expect(_enabled(tester, _skip), isFalse);
      expect(find.descendant(of: _key(_save), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    });

    testWidgets('removes a passkey after confirming in its row', (tester) async {
      final removed = <String>[];
      await tester.pumpWidget(_bare(BasePasskeys(passkeys: _passkeys, onRemove: removed.add)));

      await tester.tap(_key(_remove('cred-2')));
      await tester.pump();
      expect(removed, isEmpty);
      expect(find.text('You won’t be able to sign in with Passkey anymore.'), findsOneWidget);
      expect(_key('${_remove('cred-2')}-last-warning'), findsNothing);
      // Another passkey can't be removed while one awaits confirmation.
      expect(tester.widget<IconButton>(_key(_remove('cred-1'))).onPressed, isNull);

      await tester.tap(_key('${_remove('cred-2')}-cancel'));
      await tester.pump();
      expect(_key('${_remove('cred-2')}-confirm'), findsNothing);

      await tester.tap(_key(_remove('cred-1')));
      await tester.pump();
      await tester.tap(_key('${_remove('cred-1')}-confirm'));
      await tester.pump();
      expect(removed, ['cred-1']);
    });

    testWidgets('opens the confirmation from the remove button\'s semantic tap, unless it is locked', (tester) async {
      Semantics removeSemantics(String id) => tester.widget<Semantics>(
            find.byWidgetPredicate((w) => w is Semantics && w.properties.identifier == _remove(id)),
          );
      await tester.pumpWidget(_bare(BasePasskeys(passkeys: _passkeys, onRemove: (_) {})));

      removeSemantics('cred-1').properties.onTap!();
      await tester.pump();
      expect(_key('${_remove('cred-1')}-confirm'), findsOneWidget);
      expect(removeSemantics('cred-2').properties.onTap, isNull);
      expect(removeSemantics('cred-2').properties.enabled, isFalse);
    });

    testWidgets('warns before removing the last passkey', (tester) async {
      await tester.pumpWidget(_bare(BasePasskeys(passkeys: [_passkeys.first], onRemove: (_) {})));

      await tester.tap(_key(_remove('cred-1')));
      await tester.pump();

      expect(
        find.text('This is your last passkey. You’ll need another way to sign in, such as your password.'),
        findsOneWidget,
      );
    });

    testWidgets('shows a spinner on the passkey being removed and locks the actions', (tester) async {
      await tester.pumpWidget(
        _bare(BasePasskeys(passkeys: _passkeys, removingPasskeyId: 'cred-1', onAdd: () {}, onRemove: (_) {})),
      );

      expect(find.descendant(of: _key(_remove('cred-1')), matching: find.byType(CircularProgressIndicator)), findsOne);
      expect(tester.widget<IconButton>(_key(_remove('cred-2'))).onPressed, isNull);
      expect(_enabled(tester, _add), isFalse);
    });

    testWidgets('turns adding off with an explanation on a device without passkeys', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(_bare(BasePasskeys(isSupported: false, onAdd: () {})));

      expect(_key(_add), findsNothing);
      expect(find.text('This device doesn’t support passkeys.'), findsOneWidget);

      await tester.pumpWidget(
        _bare(
          BasePasskeys(
            isSupported: false,
            onAdd: () {},
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(state?.onAdd, isNull);
      expect(state?.isSupported, isFalse);
    });

    testWidgets('shows an error above the list, or in the add panel while it is open', (tester) async {
      await tester.pumpWidget(_bare(const BasePasskeys(passkeys: _passkeys, error: 'Something failed')));
      expect(find.text('Something failed'), findsOneWidget);

      await tester.pumpWidget(
        _bare(BasePasskeys(passkeys: _passkeys, isNaming: true, error: 'Name failed', onAdd: () {}, onSave: (_) {})),
      );
      expect(find.descendant(of: _key(_panel), matching: _key(_error)), findsOneWidget);
    });

    testWidgets('closes the add panel once a success arrives', (tester) async {
      Widget card({String? success}) => _bare(BasePasskeys(passkeys: _passkeys, success: success, onAdd: () {}));
      await tester.pumpWidget(card());
      await tester.tap(_key(_add));
      await tester.pump();
      expect(_key(_panel), findsOneWidget);

      await tester.pumpWidget(card(success: 'Passkey added.'));
      expect(_key(_panel), findsNothing);
      expect(find.text('Passkey added.'), findsOneWidget);
    });

    testWidgets('shows the loading and empty states', (tester) async {
      await tester.pumpWidget(_bare(const BasePasskeys(isLoading: true)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No passkeys yet.'), findsNothing);

      await tester.pumpWidget(_bare(const BasePasskeys()));
      expect(find.text('No passkeys yet.'), findsOneWidget);
    });

    testWidgets('omits the heading for an empty title and drops the card on request', (tester) async {
      await tester.pumpWidget(_bare(const BasePasskeys(passkeys: _passkeys, title: '', cardLayout: false)));

      expect(find.text('Passkeys'), findsNothing);
      expect(_key('thunderid-admin-passkeys-card'), findsNothing);
    });

    testWidgets('keeps the description when the title is hidden', (tester) async {
      await tester.pumpWidget(_bare(const BasePasskeys(title: '', description: 'Manage your sign-in methods')));

      expect(find.text('Passkeys'), findsNothing);
      expect(find.text('Manage your sign-in methods'), findsOneWidget);

      await tester.pumpWidget(_bare(const BasePasskeys(title: '', description: '')));
      expect(find.text('Sign in with your fingerprint, face or screen lock instead of a password.'), findsNothing);
    });

    testWidgets('names a created passkey when the app offers only saving it', (tester) async {
      final saved = <String>[];
      await tester.pumpWidget(_bare(BasePasskeys(isNaming: true, error: 'Name failed', onSave: saved.add)));

      expect(find.text('Passkey created'), findsOneWidget);
      expect(find.descendant(of: _key(_panel), matching: _key(_error)), findsOneWidget);
      expect(_key(_add), findsNothing);
      await tester.tap(_key(_skip));
      await tester.pump();
      expect(saved, ['']);
    });

    testWidgets('hands a builder the passkeys, their names and the actions the app allows', (tester) async {
      PasskeysState? state;
      final removed = <String>[];
      await tester.pumpWidget(
        _bare(
          BasePasskeys(
            passkeys: _passkeys,
            onRemove: removed.add,
            builder: (context, s) {
              state = s;
              return Text(s.passkeys.map(s.displayName).join(','));
            },
          ),
        ),
      );

      expect(find.text('Work phone,Passkey'), findsOneWidget);
      expect(state?.onAdd, isNull);
      expect(state?.onSave, isNull);
      expect(state?.nameMaxLength, 64);
      expect(_key(_remove('cred-1')), findsNothing);

      // Removing asks for confirmation under a custom UI too.
      expect(state?.onConfirmRemove, isNull);
      state?.onRemove?.call('unknown');
      await tester.pump();
      expect(state?.confirmingPasskeyId, isNull);
      state?.onRemove?.call('cred-2');
      await tester.pump();
      expect(removed, isEmpty);
      expect(state?.confirmingPasskeyId, 'cred-2');
      expect(state?.confirmingIsLast, isFalse);

      state?.onCancelRemove?.call();
      await tester.pump();
      expect(state?.confirmingPasskeyId, isNull);
      expect(state?.onConfirmRemove, isNull);

      state?.onRemove?.call('cred-2');
      await tester.pump();
      state?.onConfirmRemove?.call();
      await tester.pump();
      expect(removed, ['cred-2']);
      expect(state?.confirmingPasskeyId, isNull);
    });

    testWidgets('ignores a confirm or cancel a custom UI kept from an earlier confirmation', (tester) async {
      PasskeysState? state;
      final removed = <String>[];
      await tester.pumpWidget(
        _bare(
          BasePasskeys(
            passkeys: _passkeys,
            onRemove: removed.add,
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      state!.onRemove!('cred-1');
      await tester.pump();
      final staleConfirm = state!.onConfirmRemove!;
      final staleCancel = state!.onCancelRemove!;
      state!.onCancelRemove!();
      await tester.pump();

      staleConfirm();
      await tester.pump();
      expect(removed, isEmpty);

      // Asking again for the same passkey opens a new confirmation the old callbacks can't touch.
      state!.onRemove!('cred-1');
      await tester.pump();
      staleConfirm();
      staleCancel();
      await tester.pump();
      expect(removed, isEmpty);
      expect(state!.confirmingPasskeyId, 'cred-1');

      state!.onConfirmRemove!();
      await tester.pump();
      expect(removed, ['cred-1']);
    });

    testWidgets('tells a builder when the passkey awaiting confirmation is the last one', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(
        _bare(
          BasePasskeys(
            passkeys: [_passkeys.first],
            onRemove: (_) {},
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      state!.onRemove!('cred-1');
      await tester.pump();
      expect(state!.confirmingIsLast, isTrue);
    });

    testWidgets('takes its strings from the translation bundles', (tester) async {
      await tester.pumpWidget(
        _bare(
          const BasePasskeys(
            passkeys: _passkeys,
            preferences: ThunderIDPreferences(
              i18n: I18nPreferences(
                language: 'fr-FR',
                bundles: {
                  'fr-FR': {'user.passkeys.heading': 'Clés d’accès', 'user.passkeys.unnamed': 'Clé d’accès'},
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Clés d’accès'), findsOneWidget);
      expect(find.text('Clé d’accès'), findsOneWidget);
    });
  });

  group('Passkeys', () {
    const channel = MethodChannel('dev.thunderid/sdk');
    final List<MethodCall> log = [];
    late List<Map<String, Object?>> stored;
    Object? Function(MethodCall call)? override;
    Completer<void>? promptGate;
    Completer<void>? finishGate;
    late bool signedIn;
    late String userId;

    setUp(() {
      log.clear();
      stored = [
        {'id': 'cred-1', 'name': 'Work phone'},
      ];
      override = null;
      promptGate = null;
      finishGate = null;
      signedIn = true;
      userId = 'user-a';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        log.add(call);
        final custom = override?.call(call);
        if (custom != null) return custom;
        if (call.method == 'performPasskeyRegistration') await promptGate?.future;
        if (call.method == 'finishMePasskeyRegistration') await finishGate?.future;
        return switch (call.method) {
          'initialize' => true,
          'isSignedIn' => signedIn,
          'getUser' => {'sub': userId},
          'getMePasskeys' => {'passkeys': stored},
          'startMePasskeyRegistration' => {
              'publicKeyCredentialCreationOptions': '{"challenge":"Y2hhbGxlbmdl"}',
              'sessionToken': 'session-1',
            },
          'performPasskeyRegistration' => {
              'credentialId': 'cred-new',
              'clientDataJSON': 'Y2xpZW50',
              'attestationObject': 'YXR0',
            },
          'finishMePasskeyRegistration' => () {
              final args = call.arguments as Map;
              final passkey = {'id': 'cred-new', if (args['name'] != null) 'name': args['name']};
              stored = [...stored, passkey];
              return passkey;
            }(),
          'deleteMePasskey' => () {
              stored = stored.where((p) => p['id'] != (call.arguments as Map)['passkeyId']).toList();
              return null;
            }(),
          _ => null,
        };
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    Widget app(Widget child) => MaterialApp(
          home: ThunderIDProvider(
            config: const ThunderIDConfig(baseUrl: 'https://idp.example.com', clientId: 'test'),
            child: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        );

    int calls(String method) => log.where((c) => c.method == method).length;

    testWidgets('loads the passkeys in a card', (tester) async {
      await tester.pumpWidget(app(const Passkeys()));
      await tester.pumpAndSettle();

      expect(find.text('Work phone'), findsOneWidget);
      expect(_key('thunderid-admin-passkeys-card'), findsOneWidget);
      expect(calls('getMePasskeys'), 1);
    });

    testWidgets('adds a passkey: device prompt, then the name, then the list reloads', (tester) async {
      final gate = Completer<void>();
      promptGate = gate;
      final added = <Passkey>[];
      await tester.pumpWidget(app(Passkeys(relyingPartyId: 'example.com', editable: true, onAdded: added.add)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pump();
      expect(_key('thunderid-admin-passkeys-waiting'), findsOneWidget);
      expect(
        (log.lastWhere((c) => c.method == 'startMePasskeyRegistration').arguments as Map)['relyingPartyId'],
        'example.com',
      );
      expect(
        (log.lastWhere((c) => c.method == 'performPasskeyRegistration').arguments as Map)['creationOptionsJson'],
        '{"challenge":"Y2hhbGxlbmdl"}',
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(calls('finishMePasskeyRegistration'), 0);
      await tester.enterText(_key(_name), '  Work laptop ');
      await tester.pump();
      await tester.tap(_key(_save));
      await tester.pumpAndSettle();

      final finish = log.lastWhere((c) => c.method == 'finishMePasskeyRegistration').arguments as Map;
      expect(finish['name'], 'Work laptop');
      expect(finish['sessionToken'], 'session-1');
      expect((finish['credential'] as Map)['id'], 'cred-new');
      expect(calls('getMePasskeys'), 2);
      expect(find.text('Work laptop'), findsOneWidget);
      expect(find.text('Passkey added.'), findsOneWidget);
      expect(_key(_panel), findsNothing);
      expect(added.single.name, 'Work laptop');

      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Passkey added.'), findsNothing);
    });

    testWidgets('saves a skipped name as none', (tester) async {
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pumpAndSettle();
      await tester.tap(_key(_skip));
      await tester.pumpAndSettle();

      expect(
        (log.lastWhere((c) => c.method == 'finishMePasskeyRegistration').arguments as Map).containsKey('name'),
        isFalse,
      );
      expect(find.text('Passkey'), findsOneWidget);
    });

    testWidgets('says so when the user cancels the device prompt, and keeps the panel open', (tester) async {
      override = (call) => call.method == 'performPasskeyRegistration'
          ? throw PlatformException(code: 'PASSKEY_CANCELLED', message: 'cancelled')
          : null;
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pumpAndSettle();

      expect(find.text('Adding the passkey was cancelled or timed out.'), findsOneWidget);
      expect(find.descendant(of: _key(_panel), matching: _key(_continue)), findsOneWidget);
      expect(calls('finishMePasskeyRegistration'), 0);
    });

    testWidgets('drops the created passkey when saving it fails, with the server code as a message', (tester) async {
      override = (call) => call.method == 'finishMePasskeyRegistration'
          ? throw PlatformException(
              code: 'INVALID_INPUT',
              message: 'Name is too long',
              details: {'serverErrorCode': 'PSK-1016'},
            )
          : null;
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pumpAndSettle();
      await tester.enterText(_key(_name), 'Work laptop');
      await tester.pump();
      await tester.tap(_key(_save));
      await tester.pumpAndSettle();

      expect(find.text('Use a name of 64 characters or fewer.'), findsOneWidget);
      expect(find.text('Name is too long'), findsNothing);
      expect(_key(_name), findsNothing);
    });

    testWidgets('removes a passkey after confirmation and loads the list again', (tester) async {
      final removed = <String>[];
      await tester.pumpWidget(app(Passkeys(editable: true, onRemoved: removed.add)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_remove('cred-1')));
      await tester.pump();
      expect(
        find.text('This is your last passkey. You’ll need another way to sign in, such as your password.'),
        findsOneWidget,
      );
      await tester.tap(_key('${_remove('cred-1')}-confirm'));
      await tester.pumpAndSettle();

      expect(log.lastWhere((c) => c.method == 'deleteMePasskey').arguments, {'passkeyId': 'cred-1'});
      expect(calls('getMePasskeys'), 2);
      expect(find.text('Work phone'), findsNothing);
      expect(find.text('Passkey removed.'), findsOneWidget);
      expect(removed, ['cred-1']);
    });

    testWidgets('says why a remove was refused, without the server text', (tester) async {
      override = (call) => call.method == 'deleteMePasskey'
          ? throw PlatformException(code: 'FORBIDDEN', message: 'Account suspended')
          : null;
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_remove('cred-1')));
      await tester.pump();
      await tester.tap(_key('${_remove('cred-1')}-confirm'));
      await tester.pumpAndSettle();

      expect(
        find.text('Your account doesn’t have access to its passkeys right now. Please contact your administrator.'),
        findsOneWidget,
      );
      expect(find.text('Account suspended'), findsNothing);
      expect(find.text('Work phone'), findsOneWidget);
    });

    testWidgets('shows a translated message when the passkeys do not load', (tester) async {
      override = (call) =>
          call.method == 'getMePasskeys' ? throw PlatformException(code: 'NETWORK_ERROR', message: 'offline') : null;
      await tester.pumpWidget(app(const Passkeys()));
      await tester.pumpAndSettle();

      expect(find.text('Couldn’t load your passkeys. Please try again.'), findsOneWidget);
      expect(find.text('offline'), findsNothing);
    });

    testWidgets('hands a builder the same state and actions', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(
        app(
          Passkeys(
            editable: true,
            builder: (context, s) {
              state = s;
              return Text(s.passkeys.map(s.displayName).join(','));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Work phone'), findsOneWidget);

      state!.onAdd!();
      await tester.pumpAndSettle();
      expect(state!.isNaming, isTrue);

      state!.onSave!('Tablet');
      await tester.pumpAndSettle();
      expect(find.text('Work phone,Tablet'), findsOneWidget);
      expect(state!.success, 'Passkey added.');

      state!.onRemove!('cred-1');
      await tester.pump();
      expect(calls('deleteMePasskey'), 0);
      state!.onConfirmRemove!();
      await tester.pumpAndSettle();
      expect(find.text('Tablet'), findsOneWidget);
    });

    testWidgets('starts no second passkey while one is being named or saved', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(
        app(
          Passkeys(
            editable: true,
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      state!.onAdd!();
      await tester.pumpAndSettle();
      expect(state!.isNaming, isTrue);
      state!.onAdd!();
      await tester.pumpAndSettle();
      expect(calls('startMePasskeyRegistration'), 1);

      finishGate = Completer<void>();
      state!.onSave!('Tablet');
      await tester.pump();
      expect(state!.isSaving, isTrue);
      state!.onAdd!();
      await tester.pump();
      expect(calls('startMePasskeyRegistration'), 1);

      finishGate!.complete();
      await tester.pumpAndSettle();
      expect(state!.success, 'Passkey added.');
      expect(state!.passkeys.map((p) => p.id), ['cred-1', 'cred-new']);
    });

    testWidgets('ignores an action a custom UI kept after the app made it read-only', (tester) async {
      PasskeysState? state;
      Widget passkeys({required bool editable}) => app(
            Passkeys(
              editable: editable,
              builder: (context, s) {
                state = s;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(passkeys(editable: true));
      await tester.pumpAndSettle();
      final add = state!.onAdd!;
      state!.onRemove!('cred-1');
      await tester.pump();
      final confirm = state!.onConfirmRemove!;

      await tester.pumpWidget(passkeys(editable: false));
      await tester.pumpAndSettle();
      add();
      confirm();
      await tester.pumpAndSettle();

      expect(calls('startMePasskeyRegistration'), 0);
      expect(calls('deleteMePasskey'), 0);
    });

    testWidgets('is read-only unless the app makes it editable, under a builder too', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(app(const Passkeys()));
      await tester.pumpAndSettle();

      expect(find.text('Work phone'), findsOneWidget);
      expect(_key(_add), findsNothing);
      expect(_key(_remove('cred-1')), findsNothing);

      await tester.pumpWidget(
        app(
          Passkeys(
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(state?.passkeys.single.id, 'cred-1');
      expect(state?.onAdd, isNull);
      expect(state?.onSave, isNull);
      expect(state?.onRemove, isNull);
    });

    testWidgets('shows no passkeys and offers no actions while signed out', (tester) async {
      signedIn = false;
      PasskeysState? state;
      await tester.pumpWidget(
        app(
          Passkeys(
            editable: true,
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(state?.passkeys, isEmpty);
      expect(state?.isLoading, isFalse);
      expect(state?.onAdd, isNull);
      expect(state?.onSave, isNull);
      expect(state?.onRemove, isNull);
      expect(calls('getMePasskeys'), 0);
    });

    testWidgets('drops the previous user\'s passkeys and pending passkey across a sign-out', (tester) async {
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();
      final provider = tester.state<ThunderIDState>(find.byType(ThunderIDProvider));

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pumpAndSettle();
      expect(_key(_name), findsOneWidget);

      signedIn = false;
      await provider.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Work phone'), findsNothing);
      expect(_key(_name), findsNothing);
      expect(_key(_add), findsNothing);

      signedIn = true;
      userId = 'user-b';
      stored = [
        {'id': 'cred-b', 'name': 'Home tablet'},
      ];
      await provider.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Home tablet'), findsOneWidget);
      expect(find.text('Work phone'), findsNothing);
      expect(_key(_name), findsNothing);
      expect(_key(_panel), findsNothing);
      expect(calls('finishMePasskeyRegistration'), 0);
    });

    testWidgets('ignores a save that completes after the relying party changed', (tester) async {
      final gate = Completer<void>();
      finishGate = gate;
      final added = <Passkey>[];
      Widget passkeys(String rp) => app(Passkeys(relyingPartyId: rp, editable: true, onAdded: added.add));
      await tester.pumpWidget(passkeys('a.example.com'));
      await tester.pumpAndSettle();

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pumpAndSettle();
      await tester.tap(_key(_skip));
      await tester.pump();
      expect(calls('finishMePasskeyRegistration'), 1);

      // The relying party changes while that save is in flight, and the user starts another passkey.
      await tester.pumpWidget(passkeys('b.example.com'));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pump();
      await tester.pump();
      expect(_key(_name), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(_key(_name), findsOneWidget);
      expect(find.text('Passkey added.'), findsNothing);
      expect(added, isEmpty);
    });

    testWidgets('drops a removed passkey at once, so the last one still warns while the list reloads', (tester) async {
      stored = [
        {'id': 'cred-1', 'name': 'Work phone'},
        {'id': 'cred-2', 'name': 'Tablet'},
      ];
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();
      // The reload after the removal fails, so the list keeps what it loaded before.
      override = (call) => call.method == 'getMePasskeys' && calls('getMePasskeys') > 1
          ? throw PlatformException(code: 'NETWORK_ERROR', message: 'offline')
          : null;

      await tester.tap(_key(_remove('cred-1')));
      await tester.pump();
      await tester.tap(_key('${_remove('cred-1')}-confirm'));
      await tester.pumpAndSettle();
      expect(calls('getMePasskeys'), 2);
      expect(find.text('Work phone'), findsNothing);

      await tester.tap(_key(_remove('cred-2')));
      await tester.pump();
      expect(
        find.text('This is your last passkey. You’ll need another way to sign in, such as your password.'),
        findsOneWidget,
      );
    });

    testWidgets('keeps the created passkey when a custom UI sends a name that is too long', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(
        app(
          Passkeys(
            editable: true,
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      state!.onAdd!();
      await tester.pumpAndSettle();

      state!.onSave!('x' * 65);
      await tester.pumpAndSettle();
      expect(calls('finishMePasskeyRegistration'), 0);
      expect(state!.isNaming, isTrue);
      expect(state!.error, 'Use a name of 64 characters or fewer.');

      state!.onSave!('  ${'x' * 64}  ');
      await tester.pumpAndSettle();
      expect(calls('finishMePasskeyRegistration'), 1);
      expect(state!.success, 'Passkey added.');
    });

    testWidgets('reports an add or remove as done when the app callback throws', (tester) async {
      PasskeysState? state;
      final errors = <Object>[];
      await tester.pumpWidget(
        app(
          Passkeys(
            editable: true,
            onAdded: (_) => throw StateError('onAdded'),
            onRemoved: (_) => throw StateError('onRemoved'),
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      state!.onAdd!();
      await tester.pumpAndSettle();

      runZonedGuarded(() => state!.onSave!('Tablet'), (error, _) => errors.add(error));
      await tester.pumpAndSettle();
      expect(state!.success, 'Passkey added.');
      expect(state!.error, isNull);

      state!.onRemove!('cred-1');
      await tester.pump();
      runZonedGuarded(() => state!.onConfirmRemove!(), (error, _) => errors.add(error));
      await tester.pumpAndSettle();
      expect(state!.success, 'Passkey removed.');
      expect(state!.error, isNull);
      expect(state!.removingPasskeyId, isNull);
      expect(errors.map((e) => (e as StateError).message), ['onAdded', 'onRemoved']);
    });

    testWidgets('ignores an action a custom UI kept from the previous session or after unmounting', (tester) async {
      PasskeysState? state;
      Widget passkeys() => app(
            Passkeys(
              editable: true,
              builder: (context, s) {
                state = s;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(passkeys());
      await tester.pumpAndSettle();
      final provider = tester.state<ThunderIDState>(find.byType(ThunderIDProvider));
      state!.onRemove!('cred-1');
      await tester.pump();
      final confirm = state!.onConfirmRemove!;
      final add = state!.onAdd!;

      userId = 'user-b';
      await provider.refresh();
      await tester.pumpAndSettle();
      confirm();
      add();
      await tester.pumpAndSettle();
      expect(calls('deleteMePasskey'), 0);
      expect(calls('startMePasskeyRegistration'), 0);

      final current = state!.onAdd!;
      await tester.pumpWidget(const SizedBox());
      current();
      await tester.pump();
      expect(calls('startMePasskeyRegistration'), 0);
    });

    testWidgets('ignores a kept action once refresh() finds another user, before the widget rebinds', (tester) async {
      PasskeysState? state;
      await tester.pumpWidget(
        app(
          Passkeys(
            editable: true,
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final provider = tester.state<ThunderIDState>(find.byType(ThunderIDProvider));
      state!.onRemove!('cred-1');
      await tester.pump();
      final confirm = state!.onConfirmRemove!;
      final add = state!.onAdd!;

      userId = 'user-b';
      await provider.refresh();
      // No frame yet, so the widget still holds the previous user's binding.
      confirm();
      add();
      expect(calls('deleteMePasskey'), 0);
      expect(calls('startMePasskeyRegistration'), 0);
      await tester.pumpAndSettle();
      expect(calls('deleteMePasskey'), 0);
      expect(calls('startMePasskeyRegistration'), 0);
    });

    testWidgets('says passkeys are unavailable while sign-in runs on a backend, and offers nothing', (tester) async {
      PasskeysState? state;
      Widget passkeys({AdminWidgetBuilder<PasskeysState>? builder}) => MaterialApp(
            home: ThunderIDProvider(
              config: const ThunderIDConfig(baseUrl: 'https://idp.example.com', clientId: 'test'),
              client: _BackendModeClient(),
              child: Scaffold(body: Passkeys(editable: true, builder: builder)),
            ),
          );
      await tester.pumpWidget(passkeys());
      await tester.pumpAndSettle();
      expect(find.text('Passkeys aren’t available in this app.'), findsOneWidget);
      expect(find.text('No passkeys yet.'), findsNothing);
      expect(_key(_add), findsNothing);
      expect(calls('getMePasskeys'), 0);

      await tester.pumpWidget(
        passkeys(
          builder: (context, s) {
            state = s;
            return const SizedBox();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(state!.error, 'Passkeys aren’t available in this app.');
      expect(state!.onAdd, isNull);
      expect(state!.onSave, isNull);
      expect(state!.onRemove, isNull);
    });

    testWidgets('reports nothing to the app for a removal that settles after refresh() found another user',
        (tester) async {
      final removed = <String>[];
      final gate = Completer<void>();
      override = (call) => call.method == 'deleteMePasskey' ? gate.future.then((_) => 'done') : null;
      await tester.pumpWidget(app(Passkeys(editable: true, onRemoved: removed.add)));
      await tester.pumpAndSettle();
      final provider = tester.state<ThunderIDState>(find.byType(ThunderIDProvider));

      await tester.tap(_key(_remove('cred-1')));
      await tester.pump();
      await tester.tap(_key('${_remove('cred-1')}-confirm'));
      await tester.pump();
      expect(calls('deleteMePasskey'), 1);

      userId = 'user-b';
      await provider.refresh();
      gate.complete();
      // The removal settles before the next frame rebinds the widget.
      await tester.pump();
      expect(removed, isEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Passkey removed.'), findsNothing);
    });

    testWidgets('never opens the device prompt for a registration whose session ended', (tester) async {
      final gate = Completer<void>();
      override = (call) => call.method == 'startMePasskeyRegistration'
          ? gate.future.then(
              (_) => {
                'publicKeyCredentialCreationOptions': '{"challenge":"Y2hhbGxlbmdl"}',
                'sessionToken': 'session-1',
              },
            )
          : null;
      await tester.pumpWidget(app(const Passkeys(editable: true)));
      await tester.pumpAndSettle();
      final provider = tester.state<ThunderIDState>(find.byType(ThunderIDProvider));

      await tester.tap(_key(_add));
      await tester.pump();
      await tester.tap(_key(_continue));
      await tester.pump();
      expect(calls('startMePasskeyRegistration'), 1);

      userId = 'user-b';
      await provider.refresh();
      gate.complete();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(calls('performPasskeyRegistration'), 0);
    });

    testWidgets('drops a removal from every list under the provider, so the last one still warns', (tester) async {
      stored = [
        {'id': 'cred-1', 'name': 'Work phone'},
        {'id': 'cred-2', 'name': 'Tablet'},
      ];
      await tester.pumpWidget(
        app(const Column(children: [Passkeys(editable: true), Passkeys(editable: true)])),
      );
      await tester.pumpAndSettle();
      expect(calls('getMePasskeys'), 2);
      // The reloads after the removal fail, so each list keeps what it loaded before.
      override = (call) => call.method == 'getMePasskeys' && calls('getMePasskeys') > 2
          ? throw PlatformException(code: 'NETWORK_ERROR', message: 'offline')
          : null;

      await tester.tap(_key(_remove('cred-1')).first);
      await tester.pump();
      await tester.tap(_key('${_remove('cred-1')}-confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Work phone'), findsNothing);

      await tester.tap(_key(_remove('cred-2')).last);
      await tester.pump();
      expect(
        find.text('This is your last passkey. You’ll need another way to sign in, such as your password.'),
        findsOneWidget,
      );
    });
  });
}
