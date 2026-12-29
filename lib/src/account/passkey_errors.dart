// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';

import '../models/thunderid_error.dart';

/// Translation keys for the failures a user can act on, keyed by the server's error code.
const Map<String, String> _serverErrorKeys = {
  'PSK-1010': 'user.passkeys.error.not_found',
  'PSK-1016': 'user.passkeys.error.name_too_long',
  'SPK-1002': 'user.passkeys.error.delegated',
  'SPK-1003': 'user.passkeys.error.relying_party',
};

/// Translation keys for the failures a user can act on, keyed by the SDK's error code.
const Map<ThunderIDErrorCode, String> _sdkErrorKeys = {
  ThunderIDErrorCode.passkeyCancelled: 'user.passkeys.error.cancelled',
  ThunderIDErrorCode.passkeyNotSupported: 'user.passkeys.error.unsupported',
  ThunderIDErrorCode.passkeyAlreadyRegistered: 'user.passkeys.error.already_registered',
  ThunderIDErrorCode.forbidden: 'user.passkeys.error.forbidden',
  ThunderIDErrorCode.notFound: 'user.passkeys.error.not_found',
};

/// The server's own error code on [error], such as `PSK-1016`: from an [IAMApiException]'s
/// server error, or from the `serverErrorCode` the native SDK passes with a refused call.
String? _serverErrorCode(IAMException error) {
  if (error is IAMApiException) return error.serverError?.code;
  final cause = error.cause;
  if (cause is PlatformException) {
    final details = cause.details;
    if (details is Map && details['serverErrorCode'] is String) return details['serverErrorCode'] as String;
  }
  return null;
}

/// Picks the translation key for a failed passkey list, add or remove. The server's passkey error
/// codes and the failures of the device's passkey prompt (cancelled or timed out, not supported, a
/// passkey the device already holds) get their own message; a refusal for a missing permission
/// without one of those codes, such as a suspended account, says the account has no access to its
/// passkeys, which fits a list that can't load as well as a change; anything else falls back to
/// [fallbackKey]. The server's own text is never used.
///
/// Set [list] for the list read: a not-found without a passkey code names no passkey there, so it
/// falls back to [fallbackKey] rather than saying a passkey no longer exists.
String resolvePasskeyErrorKey(Object? error, String fallbackKey, {bool list = false}) {
  if (error is! IAMException) return fallbackKey;
  final serverKey = _serverErrorKeys[_serverErrorCode(error)];
  if (serverKey != null) return serverKey;
  if (error is IAMApiException) {
    if (error.statusCode == 403) return 'user.passkeys.error.forbidden';
    if (error.statusCode == 404) return list ? fallbackKey : 'user.passkeys.error.not_found';
  }
  if (list && error.code == ThunderIDErrorCode.notFound) return fallbackKey;
  return _sdkErrorKeys[error.code] ?? fallbackKey;
}
