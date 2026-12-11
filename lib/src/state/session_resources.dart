// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import '../models/managed_session.dart';
import '../thunderid_client.dart';
import 'resource_notifiers.dart';

/// Query key prefixes for session resources, shared with the other SDKs. An application can reuse
/// them to reload its own reads after a revocation.
abstract final class SessionQueryKeys {
  /// The signed-in user's own sessions.
  static const String meSessions = 'me-sessions';
}

/// The query and mutation over the signed-in user's own sessions (`/users/me/sessions`). These are
/// the user's own requests, so they take no fetcher: they go through [ThunderIDClient] like the
/// other `/users/me` operations.
///
/// Callers own what they create and must dispose it. Obtain the provider's instance from
/// `ThunderIDProvider.of(context).sessionResources`.
class SessionResources {
  final ThunderIDClient client;
  final ResourceInvalidator invalidator;

  SessionResources(this.client, {ResourceInvalidator? invalidator})
      : invalidator = invalidator ?? ResourceInvalidator();

  ResourceQuery<ManagedSessionListResponse> meSessionsQuery({int? limit, int? offset, bool enabled = true}) =>
      ResourceQuery(
        () => client.getMeSessions(limit: limit, offset: offset),
        key: [
          SessionQueryKeys.meSessions,
          {'limit': limit, 'offset': offset},
        ],
        invalidator: invalidator,
        enabled: enabled,
      );

  /// Revokes the session whose ID it is given, or, given `null`, every session but the current one.
  /// Either way the session lists reload.
  ResourceMutation<String?, ManagedSessionRevocationResponse> revokeMeSessionMutation({
    void Function(ManagedSessionRevocationResponse data, String? sessionId)? onSuccess,
    void Function(Object error, String? sessionId)? onError,
  }) =>
      ResourceMutation(
        (sessionId) => sessionId == null
            ? client.revokeMeSessions(excludeCurrent: true)
            : client.revokeMeSession(sessionId),
        invalidates: (_) => [
          [SessionQueryKeys.meSessions],
        ],
        invalidator: invalidator,
        onSuccess: onSuccess,
        onError: onError,
      );
}
