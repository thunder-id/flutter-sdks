// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const Map<String, Object?> _creationOptions = {
  'challenge': 'Y2hhbGxlbmdl',
  'rp': {'id': 'example.com', 'name': 'Example'},
  'user': {'id': 'dXNlci0x', 'name': 'liam'},
  'pubKeyCredParams': [
    {'type': 'public-key', 'alg': -7},
  ],
};

const Map<String, String> _attestation = {
  'credentialId': 'Y3JlZC0x',
  'clientDataJSON': 'Y2xpZW50RGF0YQ',
  'attestationObject': 'YXR0ZXN0YXRpb24',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.thunderid/sdk');
  late ThunderIDClient client;
  final List<MethodCall> log = [];
  Object? Function(MethodCall call)? respond;

  setUp(() async {
    log.clear();
    respond = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      log.add(call);
      if (call.method == 'initialize') return true;
      return respond?.call(call);
    });
    client = ThunderIDClient();
    await client.initialize(const ThunderIDConfig(baseUrl: 'https://localhost:8090', clientId: 'app'));
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Map<Object?, Object?> argsOf(String method) =>
      log.lastWhere((c) => c.method == method).arguments as Map<Object?, Object?>;

  List<String> methods() => log.map((c) => c.method).where((m) => m != 'initialize').toList();

  group('ThunderIDClient passkeys', () {
    test('getMePasskeys reads the passkeys, named or not, and skips malformed entries', () async {
      respond = (_) => {
            'passkeys': [
              {'id': 'cred-1', 'name': 'Work phone'},
              {'id': 'cred-2'},
              'not a passkey',
            ],
          };

      final response = await client.getMePasskeys();

      expect(response.passkeys.map((p) => p.id), ['cred-1', 'cred-2']);
      expect(response.passkeys.first.name, 'Work phone');
      expect(response.passkeys.last.name, isNull);
    });

    test('getMePasskeys reads an empty list the server leaves out', () async {
      respond = (_) => <String, Object?>{};

      expect((await client.getMePasskeys()).passkeys, isEmpty);
    });

    test('startMePasskeyRegistration sends the relying party only when given', () async {
      respond = (_) => {'publicKeyCredentialCreationOptions': _creationOptions, 'sessionToken': 'session-1'};

      final start = await client.startMePasskeyRegistration();
      expect(argsOf('startMePasskeyRegistration'), isEmpty);
      expect(start.sessionToken, 'session-1');
      expect(start.publicKeyCredentialCreationOptions['challenge'], 'Y2hhbGxlbmdl');

      await client.startMePasskeyRegistration(relyingPartyId: 'example.com');
      expect(argsOf('startMePasskeyRegistration'), {'relyingPartyId': 'example.com'});
    });

    test('startMePasskeyRegistration reads creation options sent as a JSON string', () async {
      respond = (_) => {
            'publicKeyCredentialCreationOptions': jsonEncode(_creationOptions),
            'sessionToken': 'session-1',
          };

      final start = await client.startMePasskeyRegistration();

      expect(start.publicKeyCredentialCreationOptions, _creationOptions);
      expect(jsonDecode(start.creationOptionsJson), _creationOptions);
    });

    test('startMePasskeyRegistration refuses a start without a session token, and no prompt opens', () async {
      respond = (call) => switch (call.method) {
            'startMePasskeyRegistration' => {
                'publicKeyCredentialCreationOptions': _creationOptions,
                'sessionToken': '',
              },
            'performPasskeyRegistration' => _attestation,
            _ => null,
          };

      await expectLater(
        client.createMePasskey(),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.serverError)),
      );
      expect(methods(), ['startMePasskeyRegistration']);
    });

    test('createMePasskey opens no prompt for a registration that is no longer current', () async {
      respond = (call) => switch (call.method) {
            'startMePasskeyRegistration' => {
                'publicKeyCredentialCreationOptions': _creationOptions,
                'sessionToken': 's',
              },
            'performPasskeyRegistration' => _attestation,
            _ => null,
          };

      await expectLater(
        client.createMePasskey(isCurrent: () => false),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.passkeyCancelled)),
      );
      expect(methods(), ['startMePasskeyRegistration']);
    });

    test('createMePasskey starts, has the device create the passkey, and saves nothing', () async {
      respond = (call) => switch (call.method) {
            'startMePasskeyRegistration' => {
                'publicKeyCredentialCreationOptions': jsonEncode(_creationOptions),
                'sessionToken': 'session-1',
              },
            'performPasskeyRegistration' => _attestation,
            _ => null,
          };

      final pending = await client.createMePasskey(relyingPartyId: 'example.com');

      expect(methods(), ['startMePasskeyRegistration', 'performPasskeyRegistration']);
      expect(jsonDecode(argsOf('performPasskeyRegistration')['creationOptionsJson']! as String), _creationOptions);
      expect(pending.sessionToken, 'session-1');
      expect(pending.credential.toJson(), {
        'id': 'Y3JlZC0x',
        'rawId': 'Y3JlZC0x',
        'response': {'attestationObject': 'YXR0ZXN0YXRpb24', 'clientDataJSON': 'Y2xpZW50RGF0YQ'},
        'type': 'public-key',
      });
    });

    test('createMePasskey refuses a credential the device returned incomplete', () async {
      respond = (call) => switch (call.method) {
            'startMePasskeyRegistration' => {
                'publicKeyCredentialCreationOptions': _creationOptions,
                'sessionToken': 's',
              },
            'performPasskeyRegistration' => {'credentialId': 'Y3JlZC0x'},
            _ => null,
          };

      await expectLater(
        client.createMePasskey(),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.passkeyFailed)),
      );
    });

    test('createMePasskey passes on a cancelled prompt', () async {
      respond = (call) => switch (call.method) {
            'startMePasskeyRegistration' => {
                'publicKeyCredentialCreationOptions': _creationOptions,
                'sessionToken': 's',
              },
            _ => throw PlatformException(code: 'PASSKEY_CANCELLED', message: 'cancelled'),
          };

      await expectLater(
        client.createMePasskey(),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.passkeyCancelled)),
      );
    });

    test('finishMePasskeyRegistration sends the credential, the session token, and a name only when set', () async {
      respond = (call) => {'id': 'Y3JlZC0x', if ((call.arguments as Map)['name'] != null) 'name': 'Work phone'};
      final registration = PendingPasskeyRegistration(
        credential: PasskeyRegistrationCredential.fromAttestationInputs(_attestation)!,
        sessionToken: 'session-1',
      );

      final named = await client.finishMePasskeyRegistration(registration, name: 'Work phone');
      expect(argsOf('finishMePasskeyRegistration'), {
        'sessionToken': 'session-1',
        'credential': registration.credential.toJson(),
        'name': 'Work phone',
      });
      expect(named.name, 'Work phone');

      final unnamed = await client.finishMePasskeyRegistration(registration, name: '');
      expect(argsOf('finishMePasskeyRegistration').containsKey('name'), isFalse);
      expect(unnamed.name, isNull);
    });

    test('deleteMePasskey sends the passkey ID', () async {
      await client.deleteMePasskey('cred/1');

      expect(argsOf('deleteMePasskey'), {'passkeyId': 'cred/1'});
    });

    test('deleteMePasskey refuses a dot segment before any call', () async {
      for (final id in ['.', '..']) {
        await expectLater(
          client.deleteMePasskey(id),
          throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.invalidInput)),
        );
      }

      expect(methods(), isEmpty);
    });

    test('a passkey prompt started while another is open is refused, and the open one settles', () async {
      final prompts = <Completer<Object?>>[];
      respond = (call) {
        final prompt = Completer<Object?>();
        prompts.add(prompt);
        return prompt.future;
      };

      final first = client.performPasskeyRegistration(creationOptionsJson: '{}');
      await pumpEventQueue();
      await expectLater(
        client.performPasskeyAuthentication(requestOptionsJson: '{}'),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.passkeyFailed)),
      );
      expect(prompts, hasLength(1));

      prompts.single.complete(_attestation);
      expect(await first, _attestation);

      // Once the open prompt settles, the next one runs.
      final next = client.performPasskeyAuthentication(requestOptionsJson: '{}');
      await pumpEventQueue();
      prompts.last.complete({'credentialId': 'Y3JlZC0x'});
      expect(await next, {'credentialId': 'Y3JlZC0x'});
      expect(prompts, hasLength(2));
    });

    test('refuses before initialization', () async {
      await expectLater(
        ThunderIDClient().getMePasskeys(),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.sdkNotInitialized)),
      );
    });
  });

  group('resolvePasskeyErrorKey', () {
    IAMException native(String code, [String? serverErrorCode]) => IAMException(
          ThunderIDErrorCode.fromString(code),
          'refused',
          cause: PlatformException(
            code: code,
            details: serverErrorCode == null ? null : {'serverErrorCode': serverErrorCode},
          ),
        );

    const fallback = 'user.passkeys.error.add';

    IAMApiException api(int status, [String? body]) => IAMApiException(
          ThunderIDErrorCode.serverError,
          'refused',
          statusCode: status,
          operation: 'getMePasskeys',
          responseBody: body,
        );

    test("maps the server's passkey codes the native SDK passes on", () {
      expect(
        resolvePasskeyErrorKey(native('INVALID_INPUT', 'PSK-1016'), fallback),
        'user.passkeys.error.name_too_long',
      );
      expect(resolvePasskeyErrorKey(native('NOT_FOUND', 'PSK-1010'), fallback), 'user.passkeys.error.not_found');
      expect(resolvePasskeyErrorKey(native('FORBIDDEN', 'SPK-1002'), fallback), 'user.passkeys.error.delegated');
      expect(
        resolvePasskeyErrorKey(native('INVALID_INPUT', 'SPK-1003'), fallback),
        'user.passkeys.error.relying_party',
      );
    });

    test("maps the server's codes on an API error, and its status without one", () {
      expect(resolvePasskeyErrorKey(api(400, '{"code":"PSK-1016"}'), fallback), 'user.passkeys.error.name_too_long');
      expect(resolvePasskeyErrorKey(api(403), fallback), 'user.passkeys.error.forbidden');
      expect(resolvePasskeyErrorKey(api(404), fallback), 'user.passkeys.error.not_found');
      expect(resolvePasskeyErrorKey(api(500), fallback), fallback);
    });

    test("maps the device prompt's failures and the SDK's refusals", () {
      expect(resolvePasskeyErrorKey(native('PASSKEY_CANCELLED'), fallback), 'user.passkeys.error.cancelled');
      expect(resolvePasskeyErrorKey(native('PASSKEY_NOT_SUPPORTED'), fallback), 'user.passkeys.error.unsupported');
      expect(
        resolvePasskeyErrorKey(native('PASSKEY_ALREADY_REGISTERED'), fallback),
        'user.passkeys.error.already_registered',
      );
      expect(resolvePasskeyErrorKey(native('FORBIDDEN'), fallback), 'user.passkeys.error.forbidden');
      expect(resolvePasskeyErrorKey(native('NOT_FOUND'), fallback), 'user.passkeys.error.not_found');
    });

    test('falls back on a not-found for the list, which names no passkey', () {
      const load = 'user.passkeys.error.load';
      const api404 = IAMApiException(
        ThunderIDErrorCode.notFound,
        'not found',
        statusCode: 404,
        operation: 'getMePasskeys',
      );

      expect(resolvePasskeyErrorKey(api404, load, list: true), load);
      expect(resolvePasskeyErrorKey(native('NOT_FOUND'), load, list: true), load);
      expect(resolvePasskeyErrorKey(api(403), load, list: true), 'user.passkeys.error.forbidden');
      expect(resolvePasskeyErrorKey(native('NOT_FOUND'), fallback), 'user.passkeys.error.not_found');
    });

    test('falls back for anything else', () {
      expect(resolvePasskeyErrorKey(native('PASSKEY_FAILED'), fallback), fallback);
      expect(resolvePasskeyErrorKey(native('SERVER_ERROR', 'USR-1027'), fallback), fallback);
      expect(resolvePasskeyErrorKey(StateError('boom'), fallback), fallback);
      expect(resolvePasskeyErrorKey(null, fallback), fallback);
    });
  });

  group('PasskeyResources', () {
    test('saving or removing a passkey reloads the passkey lists, and creating one does not', () async {
      respond = (call) => switch (call.method) {
            'startMePasskeyRegistration' => {
                'publicKeyCredentialCreationOptions': _creationOptions,
                'sessionToken': 's',
              },
            'performPasskeyRegistration' => _attestation,
            'finishMePasskeyRegistration' => {'id': 'Y3JlZC0x'},
            _ => null,
          };
      final resources = PasskeyResources(client);
      final refreshed = <String>[];
      resources.invalidator.subscribe([PasskeyQueryKeys.mePasskeys], () => refreshed.add('passkeys'));

      final create = resources.createMePasskeyMutation(relyingPartyId: 'example.com');
      final pending = await create.mutateAsync(null);
      expect(argsOf('startMePasskeyRegistration'), {'relyingPartyId': 'example.com'});
      expect(refreshed, isEmpty);

      final save = resources.saveMePasskeyMutation();
      await save.mutateAsync((registration: pending, name: '  Work phone  '));
      expect(argsOf('finishMePasskeyRegistration')['name'], 'Work phone');

      final remove = resources.deleteMePasskeyMutation();
      await remove.mutateAsync('Y3JlZC0x');
      expect(argsOf('deleteMePasskey'), {'passkeyId': 'Y3JlZC0x'});

      expect(refreshed, ['passkeys', 'passkeys']);
      create.dispose();
      save.dispose();
      remove.dispose();
    });

    test('a create disposed while the registration starts opens no device prompt', () async {
      final started = Completer<void>();
      respond = (call) async {
        if (call.method == 'performPasskeyRegistration') return _attestation;
        await started.future;
        return {'publicKeyCredentialCreationOptions': _creationOptions, 'sessionToken': 's'};
      };
      final create = PasskeyResources(client).createMePasskeyMutation();

      final result = create.mutateAsync(null);
      create.dispose();
      started.complete();

      await expectLater(
        result,
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.passkeyCancelled)),
      );
      expect(methods(), ['startMePasskeyRegistration']);
    });
  });
}
