// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

String _t(String key, [Map<String, String> params = const {}]) {
  if (params.isEmpty) return key;
  final rendered = params.entries.map((entry) => '${entry.key}=${entry.value}').join(',');
  return '$key {$rendered}';
}

ManagedSession _session(
  String id, {
  bool? isCurrent,
  String? userAgent,
  List<ManagedSessionParticipant> participants = const [],
  String? creationIp,
  String? lastActiveIp,
}) =>
    ManagedSession(
      id: id,
      authenticatedAt: '',
      createdAt: '',
      lastActiveAt: '',
      subjectId: 'user-1',
      type: 'SSO',
      isCurrent: isCurrent,
      userAgent: userAgent,
      participants: participants,
      creationIp: creationIp,
      lastActiveIp: lastActiveIp,
    );

const _app = ManagedSessionParticipant(appId: 'app-1', appName: 'Quickstart', firstJoinedAt: '', lastActiveAt: '');

void main() {
  group('describeUserAgent', () {
    final cases = <(String, String, UserAgentDescription)>[
      (
        'Chrome on macOS',
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) '
            'Chrome/129.0.0.0 Safari/537.36',
        const UserAgentDescription(browser: 'Chrome', os: 'macOS'),
      ),
      (
        'Edge on Windows',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
            'Chrome/129.0.0.0 Safari/537.36 Edg/129.0.0.0',
        const UserAgentDescription(browser: 'Edge', os: 'Windows'),
      ),
      (
        'Safari on iOS',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Version/18.0 Mobile/15E148 Safari/604.1',
        const UserAgentDescription(browser: 'Safari', os: 'iOS'),
      ),
      (
        'Firefox on Android',
        'Mozilla/5.0 (Android 14; Mobile; rv:131.0) Gecko/131.0 Firefox/131.0',
        const UserAgentDescription(browser: 'Firefox', os: 'Android'),
      ),
      (
        'the Android SDK',
        'ThunderID-Android/1.4.0 (Android 11; Redmi Note 8 Pro)',
        const UserAgentDescription(device: 'Redmi Note 8 Pro', os: 'Android'),
      ),
      (
        'the iOS SDK',
        'ThunderID-iOS/1.4.0 (iOS 15.8; iPhone 7)',
        const UserAgentDescription(device: 'iPhone 7', os: 'iOS'),
      ),
      (
        'a mobile SDK without a device',
        'ThunderID-iOS/1.4.0 (iOS 15.8)',
        const UserAgentDescription(os: 'iOS'),
      ),
      ('an unrecognized client', 'curl/8.7.1', const UserAgentDescription()),
    ];

    for (final (name, userAgent, expected) in cases) {
      test('recognizes $name', () => expect(describeUserAgent(userAgent), expected));
    }

    test('returns nothing for a missing User-Agent', () {
      expect(describeUserAgent(null), const UserAgentDescription());
      expect(describeUserAgent(''), const UserAgentDescription());
    });
  });

  group('getSessionDeviceName', () {
    test('names the browser and the operating system', () {
      final session = _session(
        'a',
        participants: [_app],
        userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
            'Chrome/129.0.0.0 Safari/537.36',
      );

      expect(getSessionDeviceName(session, _t), 'user.sessions.device {browser=Chrome,os=Windows}');
    });

    test('puts the first application in place of the browser a mobile SDK does not name', () {
      final session =
          _session('a', participants: [_app], userAgent: 'ThunderID-Android/1.4.0 (Android 14; Google Pixel 8)');

      expect(getSessionDeviceName(session, _t), 'user.sessions.device {browser=Quickstart,os=Google Pixel 8}');
    });

    test('falls back to what it knows, then to an unknown device', () {
      expect(getSessionDeviceName(_session('a', participants: [_app]), _t), 'Quickstart');
      expect(getSessionDeviceName(_session('a'), _t), 'user.sessions.unknown_device');
    });
  });

  group('getSessionIp', () {
    test('prefers where the session was last used', () {
      expect(getSessionIp(_session('a', creationIp: '198.51.100.1', lastActiveIp: '203.0.113.7')), '203.0.113.7');
    });

    test('falls back to where the session signed in, then to nothing', () {
      expect(getSessionIp(_session('a', creationIp: '198.51.100.1')), '198.51.100.1');
      expect(getSessionIp(_session('a')), isNull);
    });
  });

  group('describeSessionList', () {
    test('lists the current session first and keeps the server order for the rest', () {
      final description = describeSessionList(
        [_session('a', isCurrent: false), _session('b', isCurrent: true), _session('c', isCurrent: false)],
        3,
        _t,
      );

      expect(description.sessions.map((session) => session.id), ['b', 'a', 'c']);
    });

    test('counts every session the server reports, not only the listed page', () {
      final description = describeSessionList([_session('a', isCurrent: true)], 12, _t);

      expect(description.summary, 'user.sessions.summary {count=12}');
      expect(description.totalResults, 12);
    });

    test('says a lone current session is the only one, and says nothing for a lone other session', () {
      expect(describeSessionList([_session('a', isCurrent: true)], null, _t).summary, 'user.sessions.summary.only');
      expect(describeSessionList([_session('a', isCurrent: false)], null, _t).summary, isNull);
      expect(describeSessionList(const [], null, _t).summary, isNull);
    });

    test('offers revoking the other sessions only when there are some and the current one is known', () {
      expect(
        describeSessionList([_session('a', isCurrent: true), _session('b', isCurrent: false)], 2, _t).hasOtherSessions,
        isTrue,
      );
      expect(describeSessionList([_session('a', isCurrent: true)], 1, _t).hasOtherSessions, isFalse);
      // The current session is on another page.
      expect(describeSessionList([_session('b', isCurrent: false)], 2, _t).hasOtherSessions, isTrue);
      // No session is the current one, so revoking "the others" would revoke them all.
      expect(
        describeSessionList([_session('a', isCurrent: false), _session('b')], 2, _t).hasOtherSessions,
        isFalse,
      );
    });

    test('leaves the given list unchanged', () {
      final list = [_session('a', isCurrent: false), _session('b', isCurrent: true)];

      describeSessionList(list, 2, _t);

      expect(list.map((session) => session.id), ['a', 'b']);
    });
  });
}
