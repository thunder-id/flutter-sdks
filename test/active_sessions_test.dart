// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const Map<String, Object?> _sessionJson = {
  'id': 'sess-1',
  'subjectId': 'user-1',
  'type': 'SSO',
  'createdAt': '2026-10-14T09:00:00Z',
  'authenticatedAt': '2026-10-14T09:00:00Z',
  'lastActiveAt': '2026-10-14T09:05:00Z',
  'creationIp': '198.51.100.1',
  'isCurrent': true,
  'userAgent': 'ThunderID-Android/1.4.0 (Android 14; Google Pixel 8)',
  'participants': [
    {
      'appId': 'app-1',
      'appName': 'Quickstart',
      'firstJoinedAt': '2026-10-14T09:00:00Z',
      'lastActiveAt': '2026-10-14T09:05:00Z',
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.thunderid/sdk');
  late ThunderIDClient client;
  final List<MethodCall> log = [];
  Object? Function(MethodCall call)? respond;

  setUp(() async {
    log.clear();
    respond = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      log.add(call);
      if (call.method == 'initialize') return true;
      return respond?.call(call);
    });
    client = ThunderIDClient();
    await client.initialize(const ThunderIDConfig(baseUrl: 'https://localhost:8090', clientId: 'app'));
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Map<Object?, Object?> argsOf(String method) => log.lastWhere((c) => c.method == method).arguments as Map<Object?, Object?>;

  group('ThunderIDClient sessions', () {
    test('getMeSessions sends the paging and reads the page', () async {
      respond = (_) => {
            'totalResults': 12,
            'startIndex': 1,
            'count': 1,
            'sessions': [_sessionJson],
            'links': [
              {'href': '/users/me/sessions?offset=1', 'rel': 'next'},
            ],
          };

      final page = await client.getMeSessions(limit: 5, offset: 10);

      expect(argsOf('getMeSessions'), {'limit': 5, 'offset': 10});
      expect(page.totalResults, 12);
      expect(page.count, 1);
      expect(page.links.single.rel, 'next');
      final session = page.sessions.single;
      expect(session.id, 'sess-1');
      expect(session.isCurrent, isTrue);
      expect(session.type, 'SSO');
      expect(session.creationIp, '198.51.100.1');
      expect(session.lastActiveIp, isNull);
      expect(session.participants.single.appName, 'Quickstart');
      expect(session.participants.single.appLogoUrl, isNull);
    });

    test('getMeSessions sends nothing it was not given', () async {
      respond = (_) => {'totalResults': 0, 'sessions': <Object?>[]};

      final page = await client.getMeSessions();

      expect(argsOf('getMeSessions'), isEmpty);
      expect(page.sessions, isEmpty);
    });

    test('revokeMeSession sends the session ID and reads what revoking did', () async {
      respond = (_) => {
            'sessions': [
              {
                ..._sessionJson,
                'participants': [
                  {
                    ...(_sessionJson['participants']! as List).single as Map<String, Object?>,
                    'credentials': 'revoked',
                    'notification': 'requested',
                    'channel': 'backchannel_logout',
                  },
                ],
              },
            ],
          };

      final revoked = await client.revokeMeSession('sess/1');

      expect(argsOf('revokeMeSession'), {'sessionId': 'sess/1'});
      final participant = revoked.sessions.single.participants.single;
      expect(participant.credentials, 'revoked');
      expect(participant.notification, 'requested');
      expect(participant.channel, 'backchannel_logout');
    });

    test('revokeMeSessions keeps the current session only when asked', () async {
      respond = (_) => {
            'sessions': [_sessionJson],
          };

      await client.revokeMeSessions();
      expect(argsOf('revokeMeSessions'), {'excludeCurrent': false});

      final revoked = await client.revokeMeSessions(excludeCurrent: true);
      expect(argsOf('revokeMeSessions'), {'excludeCurrent': true});
      expect(revoked.sessions.single.id, 'sess-1');
    });

    test('a revocation with no body revokes no session', () async {
      respond = (_) => null;

      expect((await client.revokeMeSession('sess-1')).sessions, isEmpty);
      expect((await client.revokeMeSessions(excludeCurrent: true)).sessions, isEmpty);
    });

    test('maps a native refusal to its error code', () async {
      respond = (_) => throw PlatformException(code: 'FORBIDDEN', message: 'Forbidden');

      await expectLater(
        client.revokeMeSession('sess-1'),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.forbidden)),
      );
    });

    test('refuses before initialization', () async {
      await expectLater(
        ThunderIDClient().getMeSessions(),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.sdkNotInitialized)),
      );
    });
  });

  group('ManagedSession', () {
    test('reads a session with unknown values and fields, and skips malformed participants', () {
      final session = ManagedSession.fromJson(const {
        'id': 'sess-2',
        'subjectId': 'agent-1',
        'subjectType': 'workload',
        'type': 'FEDERATED',
        'createdAt': '',
        'authenticatedAt': '',
        'lastActiveAt': '',
        'somethingNew': 1,
        'participants': ['not a participant', {'appId': 'app-2', 'type': 'service'}],
      });

      expect(session.subjectType, 'workload');
      expect(session.type, 'FEDERATED');
      expect(session.isCurrent, isNull);
      expect(session.participants.single.appId, 'app-2');
      expect(session.participants.single.type, 'service');
    });
  });

  group('SessionResources', () {
    test('a revocation reloads the session lists, and null revokes every other session', () async {
      final resources = SessionResources(client);
      final refreshed = <String>[];
      resources.invalidator.subscribe(
        [
          SessionQueryKeys.meSessions,
          {'limit': 10, 'offset': null},
        ],
        () => refreshed.add('list'),
      );
      resources.invalidator.subscribe([ManagementQueryKeys.meAgents], () => refreshed.add('agents'));

      final mutation = resources.revokeMeSessionMutation();
      await mutation.mutate('sess-2');
      expect(argsOf('revokeMeSession'), {'sessionId': 'sess-2'});

      await mutation.mutate(null);
      expect(argsOf('revokeMeSessions'), {'excludeCurrent': true});

      expect(refreshed, ['list', 'list']);
      mutation.dispose();
    });
  });
}
