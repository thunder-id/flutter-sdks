// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import '../models/managed_session.dart';

/// Translates a key, substituting `{param}` placeholders from the params.
typedef SessionTranslate = String Function(String key, [Map<String, String> params]);

/// The browser and operating system a User-Agent names, or the operating system and device a
/// mobile SDK's names. A part the string doesn't reveal is `null`.
class UserAgentDescription {
  final String? browser;
  final String? device;
  final String? os;

  const UserAgentDescription({this.browser, this.device, this.os});

  @override
  bool operator ==(Object other) =>
      other is UserAgentDescription && other.browser == browser && other.device == device && other.os == os;

  @override
  int get hashCode => Object.hash(browser, device, os);

  @override
  String toString() => 'UserAgentDescription(browser: $browser, device: $device, os: $os)';
}

// The User-Agent the mobile SDKs send: `ThunderID-Android/1.4.0 (Android 14; Google Pixel 8)`, or
// the iOS equivalent. This SDK bridges to those, so its requests carry the same header. The first
// word of the comment is the operating system, the part after `;` the device.
final RegExp _nativeSdk = RegExp(r'\bThunderID-(?:Android|iOS)/\S*\s*\((\w+)[^;)]*(?:;\s*([^)]+))?\)');

// Checked in order: several browsers also carry the tokens of the ones they derive from, so Edge,
// Opera and Samsung Internet come before Chrome, and Chrome before Safari.
final List<(RegExp, String)> _browsers = [
  (RegExp(r'\bEdg(?:e|A|iOS)?/'), 'Edge'),
  (RegExp(r'\b(?:OPR|Opera)/'), 'Opera'),
  (RegExp(r'\bSamsungBrowser/'), 'Samsung Internet'),
  (RegExp(r'\b(?:Firefox|FxiOS)/'), 'Firefox'),
  (RegExp(r'\b(?:Chrome|CriOS)/'), 'Chrome'),
  (RegExp(r'\bVersion/[\d.]+.*\bSafari/'), 'Safari'),
];

final List<(RegExp, String)> _operatingSystems = [
  (RegExp(r'\bWindows\b'), 'Windows'),
  (RegExp(r'\b(?:iPhone|iPad|iPod)\b'), 'iOS'),
  (RegExp(r'\bAndroid\b'), 'Android'),
  (RegExp(r'\bCrOS\b'), 'ChromeOS'),
  (RegExp(r'\bMac OS X\b|\bMacintosh\b'), 'macOS'),
  (RegExp(r'\bLinux\b'), 'Linux'),
];

String? _firstMatch(String userAgent, List<(RegExp, String)> patterns) {
  for (final (pattern, name) in patterns) {
    if (pattern.hasMatch(userAgent)) return name;
  }
  return null;
}

/// Reads the browser and operating system from a User-Agent, or the device from a mobile SDK's,
/// for showing a session as, for example, "Chrome on macOS". It recognizes the common browsers
/// only, and is for display, never for decisions.
UserAgentDescription describeUserAgent(String? userAgent) {
  if (userAgent == null || userAgent.isEmpty) return const UserAgentDescription();

  final native = _nativeSdk.firstMatch(userAgent);
  if (native != null) {
    final device = native.group(2)?.trim();
    return UserAgentDescription(device: device == null || device.isEmpty ? null : device, os: native.group(1));
  }

  return UserAgentDescription(
    browser: _firstMatch(userAgent, _browsers),
    os: _firstMatch(userAgent, _operatingSystems),
  );
}

/// Names the device a session was created on from its User-Agent, such as "Chrome on Windows". A
/// mobile SDK's User-Agent names no browser, so the session's first application stands in for one.
/// [t] translates `user.sessions.device` and `user.sessions.unknown_device`. The result is plain
/// text.
String getSessionDeviceName(ManagedSession session, SessionTranslate t) {
  final description = describeUserAgent(session.userAgent);
  final client = description.browser ?? (session.participants.isEmpty ? null : session.participants.first.appName);
  final place = description.device ?? description.os;

  if (client != null && place != null) return t('user.sessions.device', {'browser': client, 'os': place});
  return client ?? place ?? t('user.sessions.unknown_device');
}

/// The IP address to show for a session: where it was last used, or where it signed in when no
/// later use was recorded. `null` when the server recorded none.
String? getSessionIp(ManagedSession session) => session.lastActiveIp ?? session.creationIp;

/// What a session list shows, worked out the same way by every SDK's `ActiveSessions`.
class SessionListDescription {
  /// Whether there are sessions to revoke with "revoke all others": some session other than the
  /// current one, while the current one is listed or is on another page.
  final bool hasOtherSessions;

  /// The sessions, the current one first and the rest in the server's order.
  final List<ManagedSession> sessions;

  /// The line under the heading, already translated. `null` for a lone session that isn't this
  /// device, since "your only active session" would be wrong there.
  final String? summary;

  /// How many sessions the user has in all, not only the listed page.
  final int totalResults;

  const SessionListDescription({
    required this.hasOtherSessions,
    required this.sessions,
    required this.summary,
    required this.totalResults,
  });
}

/// Describes a page of the signed-in user's sessions for display: their order, the summary line
/// and whether revoking every other session applies. [totalResults] defaults to the number of
/// [sessions]. [t] translates `user.sessions.summary` and `user.sessions.summary.only`.
SessionListDescription describeSessionList(List<ManagedSession> sessions, int? totalResults, SessionTranslate t) {
  final total = totalResults ?? sessions.length;
  final currentListed = sessions.any((session) => session.isCurrent == true);
  String? summary;

  if (total > 1) {
    summary = t('user.sessions.summary', {'count': '$total'});
  } else if (sessions.isNotEmpty && sessions.first.isCurrent == true) {
    summary = t('user.sessions.summary.only');
  }

  return SessionListDescription(
    hasOtherSessions:
        sessions.any((session) => session.isCurrent != true) && (currentListed || total > sessions.length),
    sessions: [
      ...sessions.where((session) => session.isCurrent == true),
      ...sessions.where((session) => session.isCurrent != true),
    ],
    summary: summary,
    totalResults: total,
  );
}
