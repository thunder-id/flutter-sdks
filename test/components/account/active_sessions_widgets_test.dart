// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const String _chromeOnWindows =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/129.0.0.0 Safari/537.36';

Map<String, Object?> _sessionJson(
  String id, {
  bool isCurrent = false,
  String? userAgent = _chromeOnWindows,
  List<Map<String, Object?>> participants = const [],
}) =>
    {
      'id': id,
      'subjectId': 'user-1',
      'type': 'SSO',
      'createdAt': '2026-10-14T09:00:00Z',
      'authenticatedAt': '2026-10-14T09:00:00Z',
      'lastActiveAt': '2026-10-14T09:05:00Z',
      'lastActiveIp': '203.0.113.7',
      'isCurrent': isCurrent,
      if (userAgent != null) 'userAgent': userAgent,
      'participants': participants,
    };

ManagedSession _session(
  String id, {
  bool isCurrent = false,
  String? userAgent = _chromeOnWindows,
  List<Map<String, Object?>> participants = const [],
}) =>
    ManagedSession.fromJson(_sessionJson(id, isCurrent: isCurrent, userAgent: userAgent, participants: participants));

final List<ManagedSession> _sessions = [
  _session('sess-current', isCurrent: true),
  _session(
    'sess-other',
    userAgent: 'ThunderID-Android/1.4.0 (Android 11; Redmi Note 8 Pro)',
    participants: [
      {'appId': 'app-1', 'appName': 'Quickstart', 'firstJoinedAt': '', 'lastActiveAt': ''},
    ],
  ),
];

Widget _bare(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

Finder _key(String key) => find.byKey(Key(key));

Finder _row(String id) => _key('thunderid-admin-active-sessions-row-$id');

const String _revokeOthers = 'thunderid-action-active-sessions-revokeOthers';

String _revoke(String id) => 'thunderid-action-active-sessions-revoke-$id';

void main() {
  group('BaseActiveSessions', () {
    testWidgets('names each session by its device, the current one first and marked', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: [_sessions[1], _sessions[0]])));

      expect(find.text('Active sessions'), findsOneWidget);
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(find.text('Quickstart on Redmi Note 8 Pro'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(
        tester.getTopLeft(_row('sess-current')).dy,
        lessThan(tester.getTopLeft(_row('sess-other')).dy),
      );
    });

    testWidgets('opens one session at a time to show its details and applications', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions)));

      expect(find.text('Last active'), findsNothing);
      expect(find.text('Quickstart'), findsNothing);

      await tester.tap(_row('sess-other'));
      await tester.pump();
      expect(find.text('IP address'), findsOneWidget);
      expect(find.text('203.0.113.7'), findsOneWidget);
      expect(find.text('Signed in'), findsOneWidget);
      expect(find.text('Last active'), findsOneWidget);
      expect(find.text('Applications'), findsOneWidget);
      expect(find.text('Quickstart'), findsOneWidget);

      await tester.tap(_row('sess-current'));
      await tester.pump();
      expect(find.text('Last active'), findsOneWidget);
      expect(find.text('Quickstart'), findsNothing);
      expect(find.text('Unknown'), findsOneWidget);

      await tester.tap(_row('sess-current'));
      await tester.pump();
      expect(find.text('Last active'), findsNothing);
    });

    testWidgets('offers revoking a session inside its opened details only, never the current one', (tester) async {
      final revoked = <String>[];
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, onRevoke: revoked.add)));

      expect(find.text('Revoke session'), findsNothing);
      await tester.tap(_row('sess-current'));
      await tester.pump();
      expect(find.text('Revoke session'), findsNothing);

      await tester.tap(_row('sess-other'));
      await tester.pump();
      await tester.tap(_key(_revoke('sess-other')));
      await tester.pump();
      expect(revoked, isEmpty);
      expect(find.text('Revoke the session on Quickstart on Redmi Note 8 Pro?'), findsOneWidget);

      await tester.tap(_key('${_revoke('sess-other')}-confirm'));
      await tester.pump();
      expect(revoked, ['sess-other']);
      expect(_key('${_revoke('sess-other')}-confirm'), findsNothing);
    });

    testWidgets('announces each confirmation prompt once', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, onRevoke: (_) {}, onRevokeOthers: () {})));

      await tester.tap(_row('sess-other'));
      await tester.pump();
      await tester.tap(_key(_revoke('sess-other')));
      await tester.pump();
      expect(find.bySemanticsLabel('Revoke the session on Quickstart on Redmi Note 8 Pro?'), findsOneWidget);

      await tester.tap(_key('${_revoke('sess-other')}-cancel'));
      await tester.pump();
      await tester.tap(_key(_revokeOthers));
      await tester.pump();
      expect(find.bySemanticsLabel('Revoke all other sessions? You’ll stay signed in here.'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('closes a confirmation with its session, and cancels it', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, onRevoke: (_) {})));

      await tester.tap(_row('sess-other'));
      await tester.pump();
      await tester.tap(_key(_revoke('sess-other')));
      await tester.pump();
      await tester.tap(_key('${_revoke('sess-other')}-cancel'));
      await tester.pump();
      expect(_key('${_revoke('sess-other')}-confirm'), findsNothing);

      await tester.tap(_key(_revoke('sess-other')));
      await tester.pump();
      await tester.tap(_row('sess-other'));
      await tester.pump();
      await tester.tap(_row('sess-other'));
      await tester.pump();
      expect(_key('${_revoke('sess-other')}-confirm'), findsNothing);
    });

    testWidgets('closes a confirmation for good once its session becomes the current one', (tester) async {
      Widget list({required bool otherIsCurrent}) => _bare(
            BaseActiveSessions(
              sessions: [
                _session('sess-current', isCurrent: !otherIsCurrent),
                _session('sess-other', isCurrent: otherIsCurrent),
              ],
              onRevoke: (_) {},
            ),
          );
      await tester.pumpWidget(list(otherIsCurrent: false));
      await tester.tap(_row('sess-other'));
      await tester.pump();
      await tester.tap(_key(_revoke('sess-other')));
      await tester.pump();
      expect(_key('${_revoke('sess-other')}-confirm'), findsOneWidget);

      await tester.pumpWidget(list(otherIsCurrent: true));
      expect(_key('${_revoke('sess-other')}-confirm'), findsNothing);

      await tester.pumpWidget(list(otherIsCurrent: false));
      expect(_key('${_revoke('sess-other')}-confirm'), findsNothing);
    });

    testWidgets('revokes every other session after confirmation', (tester) async {
      var revokedOthers = 0;
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, onRevokeOthers: () => revokedOthers++)));

      await tester.tap(_key(_revokeOthers));
      await tester.pump();
      expect(revokedOthers, 0);
      expect(find.text('Revoke all other sessions? You’ll stay signed in here.'), findsOneWidget);

      await tester.tap(_key('$_revokeOthers-confirm'));
      await tester.pump();
      expect(revokedOthers, 1);
    });

    testWidgets('offers revoking every other session only when there is one to revoke', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: [_sessions[0]], onRevokeOthers: () {})));
      expect(_key(_revokeOthers), findsNothing);
      expect(find.text('This is your only active session'), findsOneWidget);

      // The current session is on another page.
      await tester.pumpWidget(
        _bare(BaseActiveSessions(sessions: [_sessions[1]], totalResults: 2, onRevokeOthers: () {})),
      );
      expect(_key(_revokeOthers), findsOneWidget);

      // No session is the current one.
      await tester.pumpWidget(
        _bare(BaseActiveSessions(sessions: [_sessions[1], _session('sess-3')], onRevokeOthers: () {})),
      );
      expect(_key(_revokeOthers), findsNothing);
    });

    testWidgets('offers no revoke action unless the app allows it', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions)));
      await tester.tap(_row('sess-other'));
      await tester.pump();

      expect(find.text('Revoke session'), findsNothing);
      expect(find.text('Revoke all others'), findsNothing);
    });

    testWidgets('disables the revoke actions while one is in flight', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseActiveSessions(
            sessions: _sessions,
            revokingSessionId: 'sess-other',
            onRevoke: (_) {},
            onRevokeOthers: () {},
          ),
        ),
      );
      await tester.tap(_row('sess-other'));
      await tester.pump();

      expect(tester.widget<TextButton>(_key(_revoke('sess-other'))).onPressed, isNull);
      expect(tester.widget<TextButton>(_key(_revokeOthers)).onPressed, isNull);
      expect(
        find.descendant(of: _key(_revoke('sess-other')), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );
    });

    testWidgets('counts every session when the list is one page of them', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, totalResults: 12)));

      expect(find.text('12 active sessions · revoke any you don’t recognize'), findsOneWidget);
    });

    testWidgets('shows the loading, empty and error states', (tester) async {
      await tester.pumpWidget(_bare(const BaseActiveSessions(isLoading: true)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No active sessions.'), findsNothing);

      await tester.pumpWidget(_bare(const BaseActiveSessions()));
      expect(find.text('No active sessions.'), findsOneWidget);

      await tester.pumpWidget(_bare(const BaseActiveSessions(error: 'Something failed')));
      expect(find.text('Something failed'), findsOneWidget);
      expect(find.text('No active sessions.'), findsNothing);
    });

    testWidgets('loads an application logo over HTTPS only, and shows initials otherwise', (tester) async {
      final session = _session(
        'sess-apps',
        participants: [
          {'appId': 'app-1', 'appName': 'Store', 'appLogoUrl': 'https://example.com/store.png'},
          {'appId': 'app-2', 'appName': 'Plain', 'appLogoUrl': 'http://example.com/plain.png'},
          {'appId': 'app-3', 'appLogoUrl': 'javascript:alert(1)'},
        ],
      );
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: [session])));
      await tester.tap(_row('sess-apps'));
      await tester.pump();

      final logos = tester.widgetList<Image>(find.byType(Image)).map((image) => image.image).whereType<NetworkImage>();
      expect(logos.map((image) => image.url), ['https://example.com/store.png']);
      expect(find.text('Plain'), findsOneWidget);
      expect(find.text('app-3'), findsOneWidget);
    });

    testWidgets('omits the heading for an empty title and wraps the list in a card on request', (tester) async {
      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, title: '')));
      expect(find.text('Active sessions'), findsNothing);
      expect(_key('thunderid-admin-active-sessions-card'), findsNothing);

      await tester.pumpWidget(_bare(BaseActiveSessions(sessions: _sessions, cardLayout: true)));
      expect(_key('thunderid-admin-active-sessions-card'), findsOneWidget);
    });

    testWidgets('hands a builder the sessions, current first, and only the actions the app allows', (tester) async {
      ActiveSessionsState? state;
      final revoked = <String>[];
      await tester.pumpWidget(
        _bare(
          BaseActiveSessions(
            sessions: [_sessions[1], _sessions[0]],
            totalResults: 2,
            onRevoke: revoked.add,
            builder: (context, s) {
              state = s;
              return Text(s.sessions.map((session) => session.id).join(','));
            },
          ),
        ),
      );

      expect(find.text('sess-current,sess-other'), findsOneWidget);
      expect(state?.totalResults, 2);
      expect(state?.onRevokeOthers, isNull);
      state?.onRevoke?.call('sess-other');
      expect(revoked, ['sess-other']);
      expect(_row('sess-current'), findsNothing);
    });

    testWidgets('takes its strings from the translation bundles', (tester) async {
      await tester.pumpWidget(
        _bare(
          BaseActiveSessions(
            sessions: _sessions,
            preferences: const ThunderIDPreferences(
              i18n: I18nPreferences(
                language: 'fr-FR',
                bundles: {
                  'fr-FR': {'user.sessions.heading': 'Sessions actives', 'user.sessions.current': 'Cet appareil'},
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Sessions actives'), findsOneWidget);
      expect(find.text('Cet appareil'), findsOneWidget);
    });
  });

  group('ActiveSessions', () {
    const channel = MethodChannel('dev.thunderid/sdk');
    final List<MethodCall> log = [];
    var failLoad = false;
    Completer<void>? revokeGate;
    Completer<void>? othersGate;

    setUp(() {
      log.clear();
      failLoad = false;
      revokeGate = null;
      othersGate = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        log.add(call);
        if (call.method == 'revokeMeSession') await revokeGate?.future;
        if (call.method == 'revokeMeSessions') await othersGate?.future;
        return switch (call.method) {
          'initialize' => true,
          'isSignedIn' => false,
          'getMeSessions' => failLoad
              ? throw PlatformException(code: 'NETWORK_ERROR', message: 'offline')
              : {
                  'totalResults': 2,
                  'startIndex': 1,
                  'count': 2,
                  'sessions': [
                    _sessionJson('sess-current', isCurrent: true),
                    _sessionJson('sess-other'),
                  ],
                },
          'revokeMeSession' => null,
          'revokeMeSessions' => {
              'sessions': [_sessionJson('sess-other')],
            },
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

    testWidgets('loads the sessions in a card, with the limit it was given', (tester) async {
      await tester.pumpWidget(app(const ActiveSessions(limit: 5)));
      await tester.pumpAndSettle();

      expect(find.text('Chrome on Windows'), findsNWidgets(2));
      expect(find.text('This device'), findsOneWidget);
      expect(_key('thunderid-admin-active-sessions-card'), findsOneWidget);
      expect(log.firstWhere((c) => c.method == 'getMeSessions').arguments, {'limit': 5});
    });

    testWidgets('revokes a session after confirmation and loads the sessions again', (tester) async {
      await tester.pumpWidget(app(const ActiveSessions()));
      await tester.pumpAndSettle();
      expect(log.where((c) => c.method == 'getMeSessions'), hasLength(1));

      await tester.tap(_row('sess-other'));
      await tester.pumpAndSettle();
      await tester.tap(_key(_revoke('sess-other')));
      await tester.pumpAndSettle();
      await tester.tap(_key('${_revoke('sess-other')}-confirm'));
      await tester.pumpAndSettle();

      expect(log.firstWhere((c) => c.method == 'revokeMeSession').arguments, {'sessionId': 'sess-other'});
      expect(log.where((c) => c.method == 'getMeSessions'), hasLength(2));
    });

    testWidgets('revokes every other session, keeping the current one', (tester) async {
      await tester.pumpWidget(app(const ActiveSessions()));
      await tester.pumpAndSettle();

      await tester.tap(_key(_revokeOthers));
      await tester.pumpAndSettle();
      await tester.tap(_key('$_revokeOthers-confirm'));
      await tester.pumpAndSettle();

      expect(log.firstWhere((c) => c.method == 'revokeMeSessions').arguments, {'excludeCurrent': true});
      expect(log.where((c) => c.method == 'getMeSessions'), hasLength(2));
    });

    testWidgets('runs revokes started while one is in flight afterwards, in order, and drops repeats', (tester) async {
      final gate = Completer<void>();
      final others = Completer<void>();
      revokeGate = gate;
      othersGate = others;
      ActiveSessionsState? state;
      List<String> revokes() => log.where((c) => c.method.startsWith('revokeMe')).map((c) => c.method).toList();
      await tester.pumpWidget(
        app(
          ActiveSessions(
            builder: (context, s) {
              state = s;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      state!.onRevoke!('sess-other');
      state!.onRevokeOthers!();
      state!.onRevoke!('sess-other');
      await tester.pump();
      expect(revokes(), ['revokeMeSession']);
      expect(state!.revokingSessionId, 'sess-other');
      expect(state!.revokingOthers, isFalse);

      gate.complete();
      await tester.pumpAndSettle();
      expect(revokes(), ['revokeMeSession', 'revokeMeSessions']);
      expect(state!.revokingSessionId, isNull);
      expect(state!.revokingOthers, isTrue);

      others.complete();
      await tester.pumpAndSettle();
      expect(revokes(), ['revokeMeSession', 'revokeMeSessions']);
      expect(state!.revokingOthers, isFalse);

      state!.onRevokeOthers!();
      await tester.pumpAndSettle();
      expect(revokes(), ['revokeMeSession', 'revokeMeSessions', 'revokeMeSessions']);
    });

    testWidgets('shows a translated message when the sessions do not load', (tester) async {
      failLoad = true;
      await tester.pumpWidget(app(const ActiveSessions()));
      await tester.pumpAndSettle();

      expect(find.text('An error occurred while loading your sessions. Please try again.'), findsOneWidget);
      expect(find.text('offline'), findsNothing);
    });
  });
}
