// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import '../models/passkey.dart';
import '../thunderid_client.dart';
import 'resource_notifiers.dart';

/// Query key prefixes for passkey resources, shared with the other SDKs. An application can reuse
/// them to reload its own reads after a passkey is added or removed.
abstract final class PasskeyQueryKeys {
  /// The signed-in user's own passkeys.
  static const String mePasskeys = 'my-passkeys';
}

/// Variables of [PasskeyResources.saveMePasskeyMutation]: the passkey the device created and the
/// name to save it with (empty for none).
typedef SaveMePasskeyVariables = ({PendingPasskeyRegistration registration, String name});

/// The query and mutations over the signed-in user's own passkeys (`/users/me/passkeys`). These are
/// the user's own requests, so they take no fetcher: they go through [ThunderIDClient] like the
/// other `/users/me` operations.
///
/// Callers own what they create and must dispose it. Obtain the provider's instance from
/// `ThunderIDProvider.of(context).passkeyResources`.
class PasskeyResources {
  final ThunderIDClient client;
  final ResourceInvalidator invalidator;

  PasskeyResources(this.client, {ResourceInvalidator? invalidator})
      : invalidator = invalidator ?? ResourceInvalidator();

  final Set<String> _removedPasskeyIds = {};

  /// Set once the provider starts its session-scoped state over, so a registration started for
  /// this session never opens the device prompt after it ended.
  bool _closed = false;

  /// Marks this session's passkey state as ended. The provider calls it when the session changes.
  void close() => _closed = true;

  /// The passkeys removed through [deleteMePasskeyMutation] in this session. Every list under the
  /// provider leaves them out at once, before its reload finishes or if the reload fails, so its rows
  /// and the last-passkey warning match what the server holds.
  Set<String> get removedPasskeyIds => Set.unmodifiable(_removedPasskeyIds);

  ResourceQuery<PasskeyListResponse> mePasskeysQuery({bool enabled = true}) => ResourceQuery(
        client.getMePasskeys,
        key: const [PasskeyQueryKeys.mePasskeys],
        invalidator: invalidator,
        enabled: enabled,
      );

  /// Starts adding a passkey and has the device create it. Nothing is saved, so nothing reloads;
  /// pass the result to [saveMePasskeyMutation].
  ResourceMutation<void, PendingPasskeyRegistration> createMePasskeyMutation({
    String? relyingPartyId,
    void Function(PendingPasskeyRegistration data, void variables)? onSuccess,
    void Function(Object error, void variables)? onError,
  }) {
    // A registration whose mutation was disposed meanwhile, such as by a sign-out, or whose session
    // ended, never opens the device prompt.
    final liveness = _Liveness();
    return _LivenessMutation(
      liveness,
      (_) => client.createMePasskey(relyingPartyId: relyingPartyId, isCurrent: () => liveness.alive && !_closed),
      invalidator: invalidator,
      onSuccess: onSuccess,
      onError: onError,
    );
  }

  /// Saves the passkey the device created, with the name given (trimmed; empty for none). The
  /// passkey lists reload.
  ResourceMutation<SaveMePasskeyVariables, Passkey> saveMePasskeyMutation({
    void Function(Passkey data, SaveMePasskeyVariables variables)? onSuccess,
    void Function(Object error, SaveMePasskeyVariables variables)? onError,
  }) =>
      ResourceMutation(
        (variables) => client.finishMePasskeyRegistration(variables.registration, name: variables.name.trim()),
        invalidates: (_) => const [
          [PasskeyQueryKeys.mePasskeys],
        ],
        invalidator: invalidator,
        onSuccess: onSuccess,
        onError: onError,
      );

  /// Removes the passkey whose ID it is given. It joins [removedPasskeyIds], and the passkey lists
  /// reload.
  ResourceMutation<String, void> deleteMePasskeyMutation({
    void Function(void data, String passkeyId)? onSuccess,
    void Function(Object error, String passkeyId)? onError,
  }) =>
      ResourceMutation(
        (passkeyId) async {
          await client.deleteMePasskey(passkeyId);
          _removedPasskeyIds.add(passkeyId);
        },
        invalidates: (_) => const [
          [PasskeyQueryKeys.mePasskeys],
        ],
        invalidator: invalidator,
        onSuccess: onSuccess,
        onError: onError,
      );
}

class _Liveness {
  bool alive = true;
}

/// A mutation that marks [_liveness] dead once disposed.
class _LivenessMutation<V, R> extends ResourceMutation<V, R> {
  final _Liveness _liveness;

  _LivenessMutation(
    this._liveness,
    super.mutate, {
    super.invalidator,
    super.onSuccess,
    super.onError,
  });

  @override
  void dispose() {
    _liveness.alive = false;
    super.dispose();
  }
}
