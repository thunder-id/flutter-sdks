// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'management/json_reader.dart';

/// One of the signed-in user's passkeys.
class Passkey {
  /// The longest name the server accepts for a passkey.
  static const int nameMaxLength = 64;

  /// The base64url-encoded credential ID.
  final String id;

  /// The name the user gave the passkey, if any. The server sets no default.
  final String? name;

  const Passkey({required this.id, this.name});

  factory Passkey.fromJson(Map<String, dynamic> json) =>
      Passkey(id: readString(json, 'id'), name: readOptionalString(json, 'name'));

  Map<String, dynamic> toJson() => {'id': id, if (name != null) 'name': name};
}

/// The signed-in user's passkeys, as `GET /users/me/passkeys` returns them. The list is not paged.
class PasskeyListResponse {
  final List<Passkey> passkeys;

  const PasskeyListResponse({this.passkeys = const []});

  factory PasskeyListResponse.fromJson(Map<String, dynamic> json) => PasskeyListResponse(
        passkeys: [
          for (final passkey in readList(json, 'passkeys'))
            if (passkey is Map) Passkey.fromJson(readMap(passkey)),
        ],
      );
}

/// What the server returns when adding a passkey starts, from
/// `POST /users/me/passkeys/register/start`.
class PasskeyRegistrationStartResponse {
  /// The WebAuthn `PublicKeyCredentialCreationOptions`, with binary fields base64url-encoded.
  final Map<String, dynamic> publicKeyCredentialCreationOptions;

  /// The token to send back when finishing.
  final String sessionToken;

  const PasskeyRegistrationStartResponse({
    required this.publicKeyCredentialCreationOptions,
    required this.sessionToken,
  });

  /// Reads the response. The creation options are read as a JSON object, or as a string that
  /// holds one.
  factory PasskeyRegistrationStartResponse.fromJson(Map<String, dynamic> json) {
    var options = json['publicKeyCredentialCreationOptions'];
    if (options is String) {
      try {
        options = jsonDecode(options);
      } on FormatException {
        options = null;
      }
    }
    return PasskeyRegistrationStartResponse(
      publicKeyCredentialCreationOptions: readMap(options),
      sessionToken: readString(json, 'sessionToken'),
    );
  }

  /// The creation options as a JSON string, the form [ThunderIDClient.performPasskeyRegistration]
  /// takes.
  String get creationOptionsJson => jsonEncode(publicKeyCredentialCreationOptions);
}

/// The credential the device created, with binary fields base64url-encoded, as
/// `POST /users/me/passkeys/register/finish` takes it.
class PasskeyRegistrationCredential {
  final String id;
  final String rawId;
  final String attestationObject;
  final String clientDataJSON;
  final String type;

  const PasskeyRegistrationCredential({
    required this.id,
    String? rawId,
    required this.attestationObject,
    required this.clientDataJSON,
    this.type = 'public-key',
  }) : rawId = rawId ?? id;

  /// Reads the credential from what [ThunderIDClient.performPasskeyRegistration] returns: its
  /// `credentialId`, `clientDataJSON` and `attestationObject`. `null` when one of them is missing.
  static PasskeyRegistrationCredential? fromAttestationInputs(Map<String, String> inputs) {
    final id = inputs['credentialId'];
    final clientDataJSON = inputs['clientDataJSON'];
    final attestationObject = inputs['attestationObject'];
    if (id == null || id.isEmpty || clientDataJSON == null || attestationObject == null) return null;
    return PasskeyRegistrationCredential(id: id, attestationObject: attestationObject, clientDataJSON: clientDataJSON);
  }

  /// The credential in the WebAuthn JSON shape the server reads.
  Map<String, dynamic> toJson() => {
        'id': id,
        'rawId': rawId,
        'response': {'attestationObject': attestationObject, 'clientDataJSON': clientDataJSON},
        'type': type,
      };
}

/// A passkey the device created that has not been saved yet: the credential and the session token
/// to finish with. Pass it to [ThunderIDClient.finishMePasskeyRegistration].
class PendingPasskeyRegistration {
  final PasskeyRegistrationCredential credential;
  final String sessionToken;

  const PendingPasskeyRegistration({required this.credential, required this.sessionToken});
}
