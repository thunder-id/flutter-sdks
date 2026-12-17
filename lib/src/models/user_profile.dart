// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'attribute_verification.dart';

/// The signed-in user's profile, as returned by `GET /users/me`.
class UserProfile {
  final String id;
  final String? ouId;
  final String? type;
  final Map<String, dynamic> attributes;
  final String? display;
  final bool isReadOnly;

  /// The user's verified attributes, keyed by attribute name. Read-only: only the server records a
  /// verification. Null when the server does not report verification, so every status is unknown;
  /// empty when none is verified.
  final Map<String, VerifiedAttribute>? verifiedAttributes;

  const UserProfile({
    required this.id,
    this.ouId,
    this.type,
    this.attributes = const {},
    this.display,
    this.isReadOnly = false,
    this.verifiedAttributes,
  });

  factory UserProfile.fromMap(Map<dynamic, dynamic> map) => UserProfile(
        id: map['id'] as String? ?? '',
        ouId: map['ouId'] as String?,
        type: map['type'] as String?,
        attributes: _normalizeAttributes(map['attributes']),
        display: map['display'] as String?,
        isReadOnly: map['isReadOnly'] as bool? ?? false,
        verifiedAttributes: _verifiedAttributes(map['verifiedAttributes']),
      );
}

Map<String, VerifiedAttribute>? _verifiedAttributes(Object? value) {
  if (value is! Map) return null;
  return {
    for (final entry in value.entries)
      if (entry.value is Map)
        '${entry.key}': VerifiedAttribute.fromMap(entry.value as Map),
  };
}

/// Attribute schema metadata returned by `GET /users/me/meta`.
class AttributeSchema {
  final bool? credential;
  final String? description;
  final String? displayName;
  final String? mutability;
  final bool? readOnly;
  final String? regex;
  final bool? required;
  final List<AttributeSchema>? subAttributes;
  final String? type;
  final bool? unique;

  const AttributeSchema({
    this.credential,
    this.description,
    this.displayName,
    this.mutability,
    this.readOnly,
    this.regex,
    this.required,
    this.subAttributes,
    this.type,
    this.unique,
  });

  factory AttributeSchema.fromMap(Map<dynamic, dynamic> map) => AttributeSchema(
        credential: map['credential'] as bool?,
        description: map['description'] as String?,
        displayName: map['displayName'] as String?,
        mutability: map['mutability'] as String?,
        readOnly: map['readOnly'] as bool?,
        regex: map['regex'] as String?,
        required: map['required'] as bool?,
        subAttributes: (map['subAttributes'] as List?)
            ?.map((e) => AttributeSchema.fromMap(e as Map))
            .toList(),
        type: map['type'] as String?,
        unique: map['unique'] as bool?,
      );
}

/// A self-service flow the server names in `GET /users/me/meta`.
class SelfFlow {
  /// Handle to start the flow with.
  final String handle;

  const SelfFlow({required this.handle});

  /// Reads [value] leniently: anything but a map with a string `handle` reads as not named.
  static SelfFlow? tryFromMap(Object? value) {
    final handle = value is Map ? value['handle'] : null;
    return handle is String ? SelfFlow(handle: handle) : null;
  }

  @override
  bool operator ==(Object other) => other is SelfFlow && other.handle == handle;

  @override
  int get hashCode => handle.hashCode;
}

/// The self-service flows the server names in `GET /users/me/meta`. An entry it does not name is null.
class SelfFlows {
  /// The flow that verifies one of the user's attributes, such as their email address.
  final SelfFlow? attributeVerification;

  const SelfFlows({this.attributeVerification});

  /// Reads [value] leniently: an entry of another shape reads as not named.
  factory SelfFlows.fromMap(Object? value) => SelfFlows(
        attributeVerification:
            value is Map ? SelfFlow.tryFromMap(value['attributeVerification']) : null,
      );

  @override
  bool operator ==(Object other) =>
      other is SelfFlows && other.attributeVerification == attributeVerification;

  @override
  int get hashCode => attributeVerification.hashCode;
}

/// The signed-in user's `GET /users/me/meta`: the attribute schema and the self-service flows.
class UsersMeMetaResponse {
  /// The attribute schema, by attribute name. Empty when the server sends none.
  final Map<String, AttributeSchema> schema;

  /// The self-service flows the server names.
  final SelfFlows flows;

  const UsersMeMetaResponse({this.schema = const {}, this.flows = const SelfFlows()});

  factory UsersMeMetaResponse.fromMap(Map<dynamic, dynamic> map) {
    final schema = map['schema'];
    return UsersMeMetaResponse(
      schema: {
        if (schema is Map)
          for (final entry in schema.entries)
            if (entry.value is Map) '${entry.key}': AttributeSchema.fromMap(entry.value as Map),
      },
      flows: SelfFlows.fromMap(map['flows']),
    );
  }
}

/// The platform channel decodes nested containers as `Map<Object?, Object?>`, so a
/// plain `cast` only fixes the outermost level. Normalizing once on the way in lets
/// every downstream reader treat attributes as `Map<String, dynamic>`.
Map<String, dynamic> _normalizeAttributes(Object? value) {
  final normalized = _normalize(value);
  return normalized is Map<String, dynamic> ? normalized : <String, dynamic>{};
}

dynamic _normalize(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key.toString(): _normalize(entry.value),
    };
  }
  if (value is List) {
    return value.map(_normalize).toList();
  }
  return value;
}
