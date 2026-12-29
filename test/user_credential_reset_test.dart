// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:thunderid_flutter/src/components/management/internal/user_credential_reset_parts.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const _baseUrl = 'https://localhost:8090';

const Map<String, Object?> _configured = {
  'adminUserCredentialResetFlow': {'defaultHandle': 'configured-reset'},
};

/// Answers every request with [body] and [statusCode], and records it.
class _Server {
  final Object? body;
  final int statusCode;
  final List<ManagementRequest> requests = [];

  /// The `merged` layer of `GET /server-config/flow`.
  final Map<String, Object?> flowConfig;

  _Server({this.body, this.statusCode = 200, this.flowConfig = _configured});

  List<ManagementRequest> get executions => [
        for (final r in requests)
          if (r.url.path == '/flow/execute') r,
      ];

  Future<ManagementResponse> call(ManagementRequest request) async {
    requests.add(request);
    if (request.url.path == '/server-config/flow') {
      return ManagementResponse(statusCode: 200, statusText: 'S', body: jsonEncode({'merged': flowConfig}));
    }
    return ManagementResponse(statusCode: statusCode, statusText: 'S', body: jsonEncode(body));
  }
}

Map<String, Object?> _paused(Map<String, Object?> additionalData) => {
      'executionId': 'exec-1',
      'flowStatus': 'INCOMPLETE',
      'type': 'VIEW',
      'data': {'additionalData': additionalData},
    };

final _linkSent = _paused({'emailSent': 'true'});

Future<Object?> _failure(Future<Object?> future) => future.then<Object?>((_) => null, onError: (Object e) => e);

Matcher _flowCode(String code) => isA<AdministrationFlowError>().having((e) => e.flowCode, 'flowCode', code);

ManagedUser _user({String? status, bool isReadOnly = false}) => ManagedUser(
      id: 'u-1',
      ouId: 'ou-1',
      type: 'customer',
      isReadOnly: isReadOnly,
      status: status == null ? null : AccessStatus(value: status),
    );

void main() {
  ThunderIDManagementClient clientFor(_Server server) =>
      ThunderIDManagementClient(baseUrl: _baseUrl, fetcher: server.call);

  group('sendUserCredentialReset', () {
    test('starts the administrator-initiated reset flow for the user and credential', () async {
      final server = _Server(body: _linkSent);

      await clientFor(server).sendUserCredentialReset('u-1', 'password');

      expect(
        server.requests.map((r) => '${r.method} ${r.url.path}'),
        ['GET /server-config/flow', 'POST /flow/execute'],
      );
      expect(server.executions.single.url.toString(), '$_baseUrl/flow/execute');
      expect(jsonDecode(server.executions.single.body!), {
        'flowType': 'ADMIN_INITIATED',
        'handle': 'configured-reset',
        'inputs': {'subject': 'u-1', 'credential': 'password'},
        'verbose': true,
      });
    });

    test('runs the flow the app names, without reading the configuration', () async {
      final server = _Server(body: _linkSent);

      await clientFor(server).sendUserCredentialReset('u-1', 'password', handle: 'custom-reset');

      expect(server.requests, hasLength(1));
      expect((jsonDecode(server.executions.single.body!) as Map)['handle'], 'custom-reset');
    });

    test('sends nothing and says it is not configured when the server names no flow', () async {
      final server = _Server(body: _linkSent, flowConfig: const {});

      final error = await _failure(clientFor(server).sendUserCredentialReset('u-1', 'password'));

      expect(error, _flowCode('sendUserCredentialReset-NotConfiguredError-001'));
      expect(server.executions, isEmpty);
    });

    test("raises a refused step with the step's own code", () async {
      final server = _Server(
        body: {
          'flowStatus': 'ERROR',
          'error': {
            'code': 'FET-1114',
            'message': {'defaultValue': 'The user is suspended'},
          },
        },
      );

      final error = await _failure(clientFor(server).sendUserCredentialReset('u-1', 'password'));

      expect(error, _flowCode('FET-1114'));
      expect((error! as AdministrationFlowError).code, ThunderIDErrorCode.administrationFlowFailed);
    });

    test('a failed flow without a step code gets the generic flow code', () async {
      final error = await _failure(
        clientFor(_Server(body: {'flowStatus': 'ERROR'})).sendUserCredentialReset('u-1', 'password'),
      );

      expect(error, _flowCode('sendUserCredentialReset-FlowError-001'));
    });

    for (final (name, body) in [
      ('a paused flow that sent no email', _paused({'emailSent': 'false'})),
      ('a paused flow that does not report the email', _paused({})),
      ('a completed flow', {'flowStatus': 'COMPLETE', 'data': <String, Object?>{}}),
    ]) {
      test('$name is an unexpected state', () async {
        final error = await _failure(clientFor(_Server(body: body)).sendUserCredentialReset('u-1', 'password'));

        expect(error, _flowCode('sendUserCredentialReset-UnexpectedStateError-001'));
      });
    }

    for (final (userId, credential) in [('', 'password'), (' ', 'password'), ('u-1', ''), ('u-1', ' ')]) {
      test('refuses a blank user "$userId" or credential "$credential" before any request', () async {
        final server = _Server(body: _linkSent);

        final error = await _failure(clientFor(server).sendUserCredentialReset(userId, credential));

        expect(error, isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.invalidInput));
        expect(server.requests, isEmpty);
      });
    }

    test('keeps an HTTP refusal as an API error', () async {
      final error = await _failure(
        clientFor(_Server(statusCode: 403, body: {'code': 'FES-1017'})).sendUserCredentialReset('u-1', 'password'),
      );

      expect(error, isA<IAMApiException>().having((e) => e.statusCode, 'statusCode', 403));
    });
  });

  group('AdminCredentialReset', () {
    test('offers the text credentials of a schema, sorted', () {
      expect(
        AdminCredentialReset.resettableCredentials(const {
          'username': {'type': 'string'},
          'pin': {'type': 'number', 'credential': true},
          'password': {'type': 'string', 'credential': true},
          'passphrase': {'type': 'STRING', 'credential': true},
          'email': {'type': 'email'},
        }),
        ['passphrase', 'password'],
      );
      expect(AdminCredentialReset.resettableCredentials(null), isEmpty);
    });

    test('holds the reset for a suspended or expired account, not a locked one', () {
      expect(AdminCredentialReset.isHeld(AccessStatusValue.suspended), isTrue);
      expect(AdminCredentialReset.isHeld(AccessStatusValue.expired), isTrue);
      expect(AdminCredentialReset.isHeld(AccessStatusValue.locked), isFalse);
      expect(AdminCredentialReset.isHeld(AccessStatusValue.active), isFalse);
      expect(AdminCredentialReset.isHeld(null), isFalse);
    });

    test('the config key and input are the server names', () {
      expect(AdministrationFlowConfigKey.adminUserCredentialReset, 'adminUserCredentialResetFlow');
      expect(AdministrationFlowConfigKey.values, contains('adminUserCredentialResetFlow'));
      expect(AdministrationFlowInput.credential, 'credential');
    });
  });

  group('credentialResetOffer', () {
    test('offers the credentials of a writable user and sends only an offered name', () {
      final sent = <String>[];
      final offer = credentialResetOffer(_user(), const ['password'], sent.add, isBlocked: false);

      expect(offer.credentials, ['password']);
      expect(offer.isHeld, isFalse);
      offer.send!('password');
      offer.send!('pin');
      expect(sent, ['password']);
    });

    test('offers nothing for a read-only user, without a user or without a send', () {
      expect(
        credentialResetOffer(_user(isReadOnly: true), const ['password'], (_) {}, isBlocked: false).credentials,
        isEmpty,
      );
      expect(credentialResetOffer(null, const ['password'], (_) {}, isBlocked: false).credentials, isEmpty);
      expect(credentialResetOffer(_user(), const ['password'], null, isBlocked: false).credentials, isEmpty);
    });

    test('shows but does not send while held or blocked', () {
      final held = credentialResetOffer(_user(status: 'SUSPENDED'), const ['password'], (_) {}, isBlocked: false);
      final blocked = credentialResetOffer(_user(), const ['password'], (_) {}, isBlocked: true);

      expect(held.credentials, ['password']);
      expect(held.isHeld, isTrue);
      expect(held.send, isNull);
      expect(blocked.send, isNull);
    });

    test('reads the handle only while the action is on', () {
      const flows = {AdministrationFlowConfigKey.adminUserCredentialReset: 'reset-flow'};
      expect(adminCredentialResetFlowHandle(enabled: true, configuredFlows: flows), 'reset-flow');
      expect(adminCredentialResetFlowHandle(enabled: false, configuredFlows: flows), isNull);
      expect(adminCredentialResetFlowHandle(enabled: true, configuredFlows: const {}), isNull);
    });
  });
}
