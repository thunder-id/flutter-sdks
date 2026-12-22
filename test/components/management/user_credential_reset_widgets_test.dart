// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

/// Answers the user, their groups, the `customer` user type with [schema], the flow configuration
/// with [flowConfig], and `POST /flow/execute` with [execution]. Every request is recorded.
class _Server {
  Map<String, Object?> user;
  Object? execution;
  int executionStatus = 200;
  int configStatus = 200;

  /// When set, `POST /flow/execute` answers only once it completes.
  Completer<void>? hold;

  /// When set, a save or delete (`PUT`, `DELETE /users/<id>`) answers only once it completes.
  Completer<void>? holdWrite;

  /// When set, each save or delete waits on its own completer, added here in request order.
  List<Completer<void>>? heldWrites;
  Map<String, Object?> flowConfig = {
    'adminUserCredentialResetFlow': {'defaultHandle': 'configured-reset'},
  };
  final List<ManagementRequest> requests = [];

  _Server({required this.user, this.execution});

  ManagementResponse _json(Object? body, [int status = 200]) =>
      ManagementResponse(statusCode: status, statusText: 'S', body: jsonEncode(body));

  Future<ManagementResponse> fetch(ManagementRequest request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == '/server-config/flow') {
      return configStatus == 200 ? _json({'merged': flowConfig}) : _json({'code': 'FES-1017'}, configStatus);
    }
    if (path == '/flow/execute') {
      await hold?.future;
      return _json(execution, executionStatus);
    }
    if (path == '/user-types') {
      return _json({
        'totalResults': 1,
        'count': 1,
        'types': [
          {'id': 't-1', 'handle': 'customer', 'ouId': 'ou-1'},
        ],
      });
    }
    if (path.startsWith('/user-types/')) {
      return _json({'id': 't-1', 'handle': 'customer', 'ouId': 'ou-1', 'schema': _schema});
    }
    if (RegExp(r'^/users/[^/]+$').hasMatch(path)) {
      if (request.method != 'GET') {
        await holdWrite?.future;
        final held = Completer<void>();
        heldWrites?.add(held);
        if (heldWrites != null) await held.future;
      }
      return _json({...user, 'id': path.substring('/users/'.length)});
    }
    if (path.endsWith('/groups')) return _json({'totalResults': 0, 'groups': <Object?>[]});
    return const ManagementResponse(statusCode: 404, statusText: 'Not Found');
  }

  List<String> writes(String method) => [
        for (final r in requests)
          if (r.method == method) r.url.path,
      ];

  List<Object?> get executions => [
        for (final r in requests)
          if (r.url.path == '/flow/execute') jsonDecode(r.body!),
      ];
}

const Map<String, Object?> _schema = {
  'username': {'type': 'string'},
  'password': {'type': 'string', 'credential': true},
  'pin': {'type': 'number', 'credential': true},
};

Map<String, Object?> _userJson({String status = 'ACTIVE'}) => {
      'id': 'u-1',
      'ouId': 'ou-1',
      'type': 'customer',
      'display': 'Aiko Tanaka',
      'attributes': {'username': 'aiko'},
      'status': {'value': status},
    };

const Map<String, Object?> _linkSent = {
  'executionId': 'exec-1',
  'flowStatus': 'INCOMPLETE',
  'data': {
    'additionalData': {'emailSent': 'true'},
  },
};

Widget _app(_Server server, Widget child) => MaterialApp(
      home: ThunderIDProvider(
        config: ThunderIDConfig(
          baseUrl: 'https://idp.example.com',
          clientId: 'test',
          http: ThunderIDHttpConfig(fetcher: server.fetch),
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

Widget _bare(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

Finder _key(String key) => find.byKey(Key(key));

const _panel = 'thunderid-admin-user-details-credentials';
const _reset = 'thunderid-action-user-details-credential-reset-password';
const _held = 'thunderid-admin-user-details-credentials-held';
const _sent = 'thunderid-admin-user-details-credential-reset-sent';

ManagedUser _user({String? status, bool isReadOnly = false}) => ManagedUser(
      id: 'u-1',
      ouId: 'ou-1',
      type: 'customer',
      display: 'Aiko Tanaka',
      isReadOnly: isReadOnly,
      attributes: const {'username': 'aiko'},
      status: status == null ? null : AccessStatus(value: status),
    );

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.thunderid/sdk'),
      (call) async => call.method == 'initialize' ? true : (call.method == 'isSignedIn' ? false : null),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dev.thunderid/sdk'), null);
  });

  group('BaseUserDetails credential reset', () {
    testWidgets('asks for confirmation, then sends the reset for the credential', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(),
            resettableCredentials: const ['password'],
            onSendCredentialReset: sent.add,
          ),
        ),
      );

      expect(find.descendant(of: _key(_panel), matching: find.text('Credentials')), findsOneWidget);
      await tester.tap(_key(_reset));
      await tester.pump();
      expect(sent, isEmpty);
      expect(
        find.text(
          'Send Aiko Tanaka a reset link for password? The current value stops working as soon as the link is sent.',
        ),
        findsOneWidget,
      );

      await tester.tap(_key('$_reset-confirm'));
      await tester.pump();
      expect(sent, ['password']);
    });

    testWidgets('cancelling the confirmation sends nothing', (tester) async {
      final sent = <String>[];
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(),
            resettableCredentials: const ['password'],
            onSendCredentialReset: sent.add,
          ),
        ),
      );

      await tester.tap(_key(_reset));
      await tester.pump();
      await tester.tap(_key('$_reset-cancel'));
      await tester.pump();

      expect(sent, isEmpty);
      expect(_key(_reset), findsOneWidget);
    });

    testWidgets('names the credential in the button for assistive technology', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _bare(BaseUserDetails(user: _user(), resettableCredentials: const ['password'], onSendCredentialReset: (_) {})),
      );

      expect(find.bySemanticsLabel('Send reset link password'), findsOneWidget);
      semantics.dispose();
    });

    for (final status in ['SUSPENDED', 'EXPIRED']) {
      testWidgets('disables the reset and says why while the account is $status', (tester) async {
        await tester.pumpWidget(
          _bare(
            BaseUserDetails(
              user: _user(status: status),
              resettableCredentials: const ['password'],
              onSendCredentialReset: (_) {},
            ),
          ),
        );

        expect(tester.widget<TextButton>(_key(_reset)).onPressed, isNull);
        expect(
          find.descendant(
            of: _key(_held),
            matching: find.text("A reset link can't be sent while the account is suspended or expired."),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('keeps the reset for a locked account', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(status: 'LOCKED'),
            resettableCredentials: const ['password'],
            onSendCredentialReset: (_) {},
          ),
        ),
      );

      expect(tester.widget<TextButton>(_key(_reset)).onPressed, isNotNull);
      expect(_key(_held), findsNothing);
    });

    testWidgets('offers no reset for a read-only user or without a send', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(isReadOnly: true),
            resettableCredentials: const ['password'],
            onSendCredentialReset: (_) {},
          ),
        ),
      );
      expect(_key(_panel), findsNothing);

      await tester.pumpWidget(_bare(BaseUserDetails(user: _user(), resettableCredentials: const ['password'])));
      expect(_key(_panel), findsNothing);
    });

    testWidgets('disables the reset while another change is running', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(),
            resettableCredentials: const ['password'],
            onSendCredentialReset: (_) {},
            isUpdating: true,
          ),
        ),
      );

      expect(tester.widget<TextButton>(_key(_reset)).onPressed, isNull);
    });

    testWidgets('disables Edit and Verify while a reset link is sending', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: const ManagedUser(
              id: 'u-1',
              ouId: 'ou-1',
              type: 'customer',
              attributes: {'username': 'aiko', 'email': 'aiko@example.com'},
              verifiedAttributes: {},
            ),
            userSchema: const {
              'email': {'type': 'email'},
            },
            onUpdate: (_) {},
            onSendVerification: (_) {},
            resettableCredentials: const ['password'],
            onSendCredentialReset: (_) {},
            isSendingCredentialReset: true,
          ),
        ),
      );

      expect(tester.widget<TextButton>(_key('thunderid-action-user-details-edit')).onPressed, isNull);
      expect(
        tester.widget<TextButton>(_key('thunderid-action-user-details-verification-send-email')).onPressed,
        isNull,
      );
      expect(tester.widget<TextButton>(_key(_reset)).onPressed, isNull);
    });

    testWidgets('says the link was sent and that the current value stopped working', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(),
            resettableCredentials: const ['password'],
            onSendCredentialReset: (_) {},
            sentCredentialReset: 'password',
          ),
        ),
      );

      expect(
        find.descendant(
          of: _key(_sent),
          matching: find.text(
            'Reset link sent for password. The current value no longer works until the user sets a new one.',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('hands a custom render the credentials, the hold and a send that takes offered names', (tester) async {
      final sent = <String>[];
      UserDetailsState? seen;
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(),
            resettableCredentials: const ['password'],
            onSendCredentialReset: sent.add,
            sentCredentialReset: 'password',
            builder: (context, state) {
              seen = state;
              return const SizedBox();
            },
          ),
        ),
      );

      expect(seen!.resettableCredentials, ['password']);
      expect(seen!.credentialResetHeld, isFalse);
      expect(seen!.sentCredentialReset, 'password');
      seen!.onSendCredentialReset!('password');
      seen!.onSendCredentialReset!('pin');
      expect(sent, ['password']);
    });

    testWidgets('hands a custom render no send while the account is held', (tester) async {
      UserDetailsState? seen;
      await tester.pumpWidget(
        _bare(
          BaseUserDetails(
            user: _user(status: 'SUSPENDED'),
            resettableCredentials: const ['password'],
            onSendCredentialReset: (_) {},
            builder: (context, state) {
              seen = state;
              return const SizedBox();
            },
          ),
        ),
      );

      expect(seen!.credentialResetHeld, isTrue);
      expect(seen!.onSendCredentialReset, isNull);
    });
  });

  group('UserDetails credential reset', () {
    testWidgets('offers the text credentials of the user type and sends the reset through the flow', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent);
      await tester.pumpWidget(_app(server, const UserDetails(userId: 'u-1', credentialReset: true)));
      await tester.pumpAndSettle();

      expect(_key(_reset), findsOneWidget);
      expect(_key('thunderid-action-user-details-credential-reset-pin'), findsNothing);

      await tester.tap(_key(_reset));
      await tester.pump();
      await tester.tap(_key('$_reset-confirm'));
      await tester.pumpAndSettle();

      expect(server.executions, [
        {
          'flowType': 'ADMIN_INITIATED',
          'handle': 'configured-reset',
          'inputs': {'subject': 'u-1', 'credential': 'password'},
          'verbose': true,
        },
      ]);
      expect(_key(_sent), findsOneWidget);
    });

    testWidgets('shows a translated error when the flow refuses the reset', (tester) async {
      final server = _Server(
        user: _userJson(),
        execution: {
          'flowStatus': 'ERROR',
          'error': {
            'code': 'FET-1114',
            'message': {'defaultValue': 'server text'},
          },
        },
      );
      await tester.pumpWidget(_app(server, const UserDetails(userId: 'u-1', credentialReset: true)));
      await tester.pumpAndSettle();

      await tester.tap(_key(_reset));
      await tester.pump();
      await tester.tap(_key('$_reset-confirm'));
      await tester.pumpAndSettle();

      expect(find.text('Could not send the reset link. Please try again.'), findsOneWidget);
      expect(find.text('server text'), findsNothing);
      expect(_key(_sent), findsNothing);
    });

    testWidgets('a second send before the first answers starts no second flow', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..hold = Completer<void>();
      UserDetailsState? seen;
      await tester.pumpWidget(
        _app(
          server,
          UserDetails(
            userId: 'u-1',
            credentialReset: true,
            builder: (context, state) {
              seen = state;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final send = seen!.onSendCredentialReset!;
      send('password');
      send('password');
      await tester.pump();
      server.hold!.complete();
      await tester.pumpAndSettle();

      expect(server.executions, hasLength(1));
      expect(seen!.sentCredentialReset, 'password');
    });

    testWidgets('a send kept from the previous user sends nothing once the user changes', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent);
      UserDetailsState? seen;
      Widget details(String userId) => _app(
            server,
            UserDetails(
              userId: userId,
              credentialReset: true,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details('u-1'));
      await tester.pumpAndSettle();
      final stale = seen!.onSendCredentialReset!;

      await tester.pumpWidget(details('u-2'));
      await tester.pumpAndSettle();
      stale('password');
      await tester.pumpAndSettle();

      expect(server.executions, isEmpty);
    });

    testWidgets('a send kept from before the reset was turned off sends nothing', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent);
      UserDetailsState? seen;
      Widget details({required bool credentialReset}) => _app(
            server,
            UserDetails(
              userId: 'u-1',
              credentialReset: credentialReset,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details(credentialReset: true));
      await tester.pumpAndSettle();
      final stale = seen!.onSendCredentialReset!;

      await tester.pumpWidget(details(credentialReset: false));
      await tester.pumpAndSettle();
      expect(seen!.onSendCredentialReset, isNull);
      stale('password');
      await tester.pumpAndSettle();

      expect(server.executions, isEmpty);
    });

    testWidgets('a send kept past unmount sends nothing', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent);
      UserDetailsState? seen;
      await tester.pumpWidget(
        _app(
          server,
          UserDetails(
            userId: 'u-1',
            credentialReset: true,
            builder: (context, state) {
              seen = state;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final stale = seen!.onSendCredentialReset!;

      await tester.pumpWidget(const SizedBox());
      stale('password');
      await tester.pumpAndSettle();

      expect(server.executions, isEmpty);
    });

    testWidgets('a save or delete kept from the previous user changes nothing once the user changes', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent);
      UserDetailsState? seen;
      Widget details(String userId) => _app(
            server,
            UserDetails(
              userId: userId,
              editable: true,
              deletable: true,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details('u-1'));
      await tester.pumpAndSettle();
      final save = seen!.onUpdate!;
      final delete = seen!.onDelete!;

      await tester.pumpWidget(details('u-2'));
      await tester.pumpAndSettle();
      save({'username': 'changed'});
      delete();
      await tester.pumpAndSettle();

      expect(server.writes('PUT'), isEmpty);
      expect(server.writes('DELETE'), isEmpty);
    });

    testWidgets('a save still running when the reset is turned on holds the reset until it answers', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..holdWrite = Completer<void>();
      UserDetailsState? seen;
      Widget details({required bool credentialReset}) => _app(
            server,
            UserDetails(
              userId: 'u-1',
              editable: true,
              credentialReset: credentialReset,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details(credentialReset: false));
      await tester.pumpAndSettle();
      seen!.onUpdate!({'username': 'changed'});
      await tester.pump();

      await tester.pumpWidget(details(credentialReset: true));
      await tester.pumpAndSettle();
      expect(seen!.isUpdating, isTrue);
      seen!.onSendCredentialReset?.call('password');
      await tester.pump();
      expect(server.executions, isEmpty);

      server.holdWrite!.complete();
      await tester.pumpAndSettle();
      expect(seen!.isUpdating, isFalse);
      seen!.onSendCredentialReset!('password');
      await tester.pumpAndSettle();
      expect(server.executions, hasLength(1));
    });

    testWidgets('a delete still running when the reset is turned on holds the reset until it answers', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..holdWrite = Completer<void>();
      UserDetailsState? seen;
      Widget details({required bool credentialReset}) => _app(
            server,
            UserDetails(
              userId: 'u-1',
              deletable: true,
              credentialReset: credentialReset,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details(credentialReset: false));
      await tester.pumpAndSettle();
      seen!.onDelete!();
      await tester.pump();

      await tester.pumpWidget(details(credentialReset: true));
      await tester.pumpAndSettle();
      expect(seen!.isDeleting, isTrue);
      seen!.onSendCredentialReset?.call('password');
      await tester.pump();
      expect(server.executions, isEmpty);

      server.holdWrite!.complete();
      await tester.pumpAndSettle();
      expect(seen!.isDeleting, isFalse);
    });

    testWidgets('a second delete keeps the user busy until both deletes answer', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..heldWrites = [];
      UserDetailsState? seen;
      await tester.pumpWidget(
        _app(
          server,
          UserDetails(
            userId: 'u-1',
            deletable: true,
            credentialReset: true,
            builder: (context, state) {
              seen = state;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      seen!.onDelete!();
      seen!.onDelete!();
      await tester.pump();
      expect(server.heldWrites, hasLength(2));

      server.heldWrites![0].complete();
      await tester.pumpAndSettle();
      expect(seen!.isDeleting, isTrue);
      seen!.onSendCredentialReset?.call('password');
      await tester.pump();
      expect(server.executions, isEmpty);

      server.heldWrites![1].complete();
      await tester.pumpAndSettle();
      expect(seen!.isDeleting, isFalse);
    });

    testWidgets('turning the reset off and on while a send runs allows no second send', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..hold = Completer<void>();
      UserDetailsState? seen;
      Widget details({required bool credentialReset}) => _app(
            server,
            UserDetails(
              userId: 'u-1',
              credentialReset: credentialReset,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details(credentialReset: true));
      await tester.pumpAndSettle();
      seen!.onSendCredentialReset!('password');
      await tester.pump();

      await tester.pumpWidget(details(credentialReset: false));
      await tester.pumpAndSettle();
      await tester.pumpWidget(details(credentialReset: true));
      await tester.pumpAndSettle();
      expect(seen!.isSendingCredentialReset, isTrue);
      seen!.onSendCredentialReset?.call('password');
      await tester.pump();
      expect(server.executions, hasLength(1));

      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(seen!.isSendingCredentialReset, isFalse);
      expect(server.executions, hasLength(1));
    });

    testWidgets('returning to a user whose send still runs allows no second send', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..hold = Completer<void>();
      UserDetailsState? seen;
      Widget details(String userId) => _app(
            server,
            UserDetails(
              userId: userId,
              credentialReset: true,
              builder: (context, state) {
                seen = state;
                return const SizedBox();
              },
            ),
          );
      await tester.pumpWidget(details('u-1'));
      await tester.pumpAndSettle();
      seen!.onSendCredentialReset!('password');
      await tester.pump();

      await tester.pumpWidget(details('u-2'));
      await tester.pumpAndSettle();
      seen!.onSendCredentialReset!('password');
      await tester.pump();
      expect(server.executions, hasLength(2));

      await tester.pumpWidget(details('u-1'));
      await tester.pumpAndSettle();
      expect(seen!.isSendingCredentialReset, isTrue);
      seen!.onSendCredentialReset?.call('password');
      await tester.pump();
      expect(server.executions, hasLength(2));

      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(seen!.isSendingCredentialReset, isFalse);
      expect([for (final e in server.executions) ((e! as Map)['inputs'] as Map)['subject']], ['u-1', 'u-2']);
    });

    testWidgets('says the reset settings could not be loaded when the flow configuration read fails', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..configStatus = 500;
      await tester.pumpWidget(_app(server, const UserDetails(userId: 'u-1', credentialReset: true)));
      await tester.pumpAndSettle();

      expect(find.text('The credential reset settings could not be loaded.'), findsOneWidget);
      expect(_key(_panel), findsNothing);
    });

    testWidgets('shows an expired account as Expired', (tester) async {
      final server = _Server(user: _userJson(status: 'EXPIRED'), execution: _linkSent);
      await tester.pumpWidget(_app(server, const UserDetails(userId: 'u-1', credentialReset: true)));
      await tester.pumpAndSettle();

      expect(find.text('Expired'), findsOneWidget);
      expect(tester.widget<TextButton>(_key(_reset)).onPressed, isNull);
      expect(_key(_held), findsOneWidget);
    });

    testWidgets('offers no reset when the server configures no flow', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent)..flowConfig = {};
      await tester.pumpWidget(_app(server, const UserDetails(userId: 'u-1', credentialReset: true)));
      await tester.pumpAndSettle();

      expect(_key(_panel), findsNothing);
    });

    testWidgets('reads neither the flow nor the user type while the reset is off', (tester) async {
      final server = _Server(user: _userJson(), execution: _linkSent);
      await tester.pumpWidget(_app(server, const UserDetails(userId: 'u-1')));
      await tester.pumpAndSettle();

      expect(_key(_panel), findsNothing);
      expect(
        server.requests.where((r) => r.url.path == '/server-config/flow' || r.url.path.startsWith('/user-types')),
        isEmpty,
      );
    });
  });
}
