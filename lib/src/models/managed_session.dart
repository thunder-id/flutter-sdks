// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'management/json_reader.dart';
import 'management/management_page.dart';

/// An application, or an agent with its own OAuth client, that has used a session.
///
/// The string fields that hold one of a few values are kept as the server sent them, so a value
/// this SDK does not know yet still reads.
class ManagedSessionParticipant {
  /// The application's ID, or the agent's.
  final String appId;

  /// The application's logo URL, when it sets one. It comes from the server, so check its scheme
  /// before loading it.
  final String? appLogoUrl;

  /// The application's name, or the agent's display value, when either can be found.
  final String? appName;

  /// Only in a revocation response, when [notification] is `requested` or `failed`: how the
  /// application is asked to sign out, such as `backchannel_logout`.
  final String? channel;

  /// Only in a revocation response: `revoked` when the application's grant in the session was
  /// revoked, `none_held` when its tokens stay valid.
  final String? credentials;
  final String firstJoinedAt;
  final String lastActiveAt;

  /// Only in a revocation response: `requested`, `not_supported` or `failed`.
  final String? notification;

  /// The organization unit the application signed in under, when the sign-in had one.
  final String? ouId;

  /// `app` or `agent`, when it can be found.
  final String? type;

  const ManagedSessionParticipant({
    required this.appId,
    this.appLogoUrl,
    this.appName,
    this.channel,
    this.credentials,
    required this.firstJoinedAt,
    required this.lastActiveAt,
    this.notification,
    this.ouId,
    this.type,
  });

  factory ManagedSessionParticipant.fromJson(Map<String, dynamic> json) => ManagedSessionParticipant(
        appId: readString(json, 'appId'),
        appLogoUrl: readOptionalString(json, 'appLogoUrl'),
        appName: readOptionalString(json, 'appName'),
        channel: readOptionalString(json, 'channel'),
        credentials: readOptionalString(json, 'credentials'),
        firstJoinedAt: readString(json, 'firstJoinedAt'),
        lastActiveAt: readString(json, 'lastActiveAt'),
        notification: readOptionalString(json, 'notification'),
        ouId: readOptionalString(json, 'ouId'),
        type: readOptionalString(json, 'type'),
      );
}

/// A live session recorded by the ThunderID server, distinct from the tokens the SDK holds for the
/// signed-in user.
class ManagedSession {
  final String id;
  final String? absoluteExpiresAt;
  final String authenticatedAt;
  final String createdAt;
  final String? creationIp;
  final String? idleExpiresAt;

  /// Only on the signed-in user's own sessions: whether this session issued the access token the
  /// request was made with. Every session can be false.
  final bool? isCurrent;
  final String lastActiveAt;
  final String? lastActiveIp;

  /// The applications and agents that have used the session, first joined first.
  final List<ManagedSessionParticipant> participants;

  /// The display value of the user or agent the session belongs to. Never set on the signed-in
  /// user's own sessions.
  final String? subjectDisplayName;
  final String subjectId;

  /// `user` or `agent`, when the subject can be found.
  final String? subjectType;

  /// `SSO` when later sign-ins can reuse the session, `DIRECT` when it was recorded for one
  /// sign-in alone.
  final String type;

  /// The User-Agent of the client that created the session, as that client sent it. Show it as
  /// plain text only.
  final String? userAgent;

  const ManagedSession({
    required this.id,
    this.absoluteExpiresAt,
    required this.authenticatedAt,
    required this.createdAt,
    this.creationIp,
    this.idleExpiresAt,
    this.isCurrent,
    required this.lastActiveAt,
    this.lastActiveIp,
    this.participants = const [],
    this.subjectDisplayName,
    required this.subjectId,
    this.subjectType,
    required this.type,
    this.userAgent,
  });

  factory ManagedSession.fromJson(Map<String, dynamic> json) => ManagedSession(
        id: readString(json, 'id'),
        absoluteExpiresAt: readOptionalString(json, 'absoluteExpiresAt'),
        authenticatedAt: readString(json, 'authenticatedAt'),
        createdAt: readString(json, 'createdAt'),
        creationIp: readOptionalString(json, 'creationIp'),
        idleExpiresAt: readOptionalString(json, 'idleExpiresAt'),
        isCurrent: readOptionalBool(json, 'isCurrent'),
        lastActiveAt: readString(json, 'lastActiveAt'),
        lastActiveIp: readOptionalString(json, 'lastActiveIp'),
        participants: [
          for (final participant in readList(json, 'participants'))
            if (participant is Map) ManagedSessionParticipant.fromJson(readMap(participant)),
        ],
        subjectDisplayName: readOptionalString(json, 'subjectDisplayName'),
        subjectId: readString(json, 'subjectId'),
        subjectType: readOptionalString(json, 'subjectType'),
        type: readString(json, 'type'),
        userAgent: readOptionalString(json, 'userAgent'),
      );
}

List<ManagedSession> _readSessions(Map<String, dynamic> json) => [
      for (final session in readList(json, 'sessions'))
        if (session is Map) ManagedSession.fromJson(readMap(session)),
    ];

/// One page of sessions.
class ManagedSessionListResponse {
  final int count;
  final List<ManagementPaginationLink> links;
  final List<ManagedSession> sessions;
  final int startIndex;
  final int totalResults;

  const ManagedSessionListResponse({
    required this.count,
    this.links = const [],
    required this.sessions,
    required this.startIndex,
    required this.totalResults,
  });

  factory ManagedSessionListResponse.fromJson(Map<String, dynamic> json) {
    final sessions = _readSessions(json);
    return ManagedSessionListResponse(
      count: readInt(json, 'count', sessions.length),
      links: [
        for (final link in readList(json, 'links'))
          if (link is Map) ManagementPaginationLink.fromJson(readMap(link)),
      ],
      sessions: sessions,
      startIndex: readInt(json, 'startIndex'),
      totalResults: readInt(json, 'totalResults', sessions.length),
    );
  }
}

/// The sessions a revocation ended, each with what revoking it did for each of its applications.
/// Empty when there was nothing to revoke.
class ManagedSessionRevocationResponse {
  final List<ManagedSession> sessions;

  const ManagedSessionRevocationResponse({this.sessions = const []});

  factory ManagedSessionRevocationResponse.fromJson(Map<String, dynamic> json) =>
      ManagedSessionRevocationResponse(sessions: _readSessions(json));
}
