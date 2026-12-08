// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:material_ui/material_ui.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

import 'stories.dart';

/// Sample sessions for the sample story: this device, a desktop browser and a mobile app.
final List<ManagedSession> _sampleSessions = [
  ManagedSession.fromJson(const {
    'id': 'sess-this',
    'subjectId': 'usr-liam',
    'type': 'SSO',
    'isCurrent': true,
    'createdAt': '2026-12-08T08:00:00Z',
    'authenticatedAt': '2026-12-08T08:00:00Z',
    'lastActiveAt': '2026-12-08T09:30:00Z',
    'lastActiveIp': '203.0.113.7',
    'userAgent': 'ThunderID-iOS/1.20.0 (iOS 18.1; iPhone 15)',
    'participants': [
      {'appId': 'app-wayfinder', 'appName': 'Wayfinder', 'firstJoinedAt': '', 'lastActiveAt': ''},
    ],
  }),
  ManagedSession.fromJson(const {
    'id': 'sess-desktop',
    'subjectId': 'usr-liam',
    'type': 'SSO',
    'createdAt': '2026-12-07T14:00:00Z',
    'authenticatedAt': '2026-12-07T14:00:00Z',
    'lastActiveAt': '2026-12-07T18:12:00Z',
    'creationIp': '198.51.100.1',
    'userAgent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/129.0.0.0 Safari/537.36',
    'participants': [
      {'appId': 'app-wayfinder', 'appName': 'Wayfinder', 'firstJoinedAt': '', 'lastActiveAt': ''},
      {'appId': 'app-console', 'appName': 'Console', 'firstJoinedAt': '', 'lastActiveAt': ''},
    ],
  }),
];

ThunderIDPreferences _prefs(StoryContext s) =>
    ThunderIDPreferences(theme: ThemePreferences(mode: s.dark ? 'dark' : 'light'));

final List<ComponentDef> activeSessionsComponentDefs = [
  ComponentDef(
    id: 'activeSessions',
    name: 'ActiveSessions',
    category: 'Presentation',
    defaults: const {'cardLayout': true, 'revocable': true, 'state': 'data'},
    controls: const [ControlDef.toggle('cardLayout')],
    stories: const [
      StoryDef(
        'base',
        'Sample',
        controls: [
          ControlDef.toggle('cardLayout'),
          ControlDef.toggle('revocable'),
          ControlDef.choice('state', ['data', 'loading', 'empty', 'error']),
        ],
      ),
      StoryDef('connected', 'Signed-in user'),
    ],
    build: (context, s) {
      if (s.story == 'connected') {
        if (!ThunderIDProvider.of(context).isSignedIn) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Text("Sign in to show the signed-in user's own sessions.", textAlign: TextAlign.center),
          );
        }
        return ActiveSessions(cardLayout: s.flag('cardLayout'), preferences: _prefs(s));
      }
      final state = s.text('state');
      final revocable = s.flag('revocable');
      return BaseActiveSessions(
        sessions: state == 'data' ? _sampleSessions : const [],
        isLoading: state == 'loading',
        error: state == 'error' ? 'An error occurred while loading your sessions. Please try again.' : null,
        cardLayout: s.flag('cardLayout'),
        onRevoke: revocable ? (id) => s.emit('onRevoke($id)') : null,
        onRevokeOthers: revocable ? () => s.emit('onRevokeOthers') : null,
        preferences: _prefs(s),
      );
    },
    code: (s) {
      if (s.story == 'connected') return 'ActiveSessions(${s.flag('cardLayout') ? '' : 'cardLayout: false'})';
      return 'BaseActiveSessions(\n'
          '  sessions: sessions,\n'
          '${s.flag('cardLayout') ? '  cardLayout: true,\n' : ''}'
          '${s.flag('revocable') ? '  onRevoke: (id) {},\n  onRevokeOthers: () {},\n' : ''}'
          ')';
    },
  ),
];
