// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thunderid_flutter/src/backend/resolve_backend_endpoints.dart';
import 'package:thunderid_flutter/src/telemetry/client_telemetry.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const _wellKnown = 'https://accounts.example.com/.well-known/openid-configuration';
const _discoveryOnly = ThunderIDConfig(clientId: 'app', endpoints: EndpointsConfig(wellKnown: _wellKnown));

Matcher _invalidConfiguration([Object? message]) => throwsA(
      isA<IAMException>()
          .having((e) => e.code, 'code', ThunderIDErrorCode.invalidConfiguration)
          .having((e) => e.message, 'message', message ?? anything),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.thunderid/sdk');
  final List<MethodCall> log = [];
  late ThunderIDClient client;

  setUp(() {
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      log.add(call);
      switch (call.method) {
        case 'initialize':
        case 'reInitialize':
          return true;
        case 'buildSignInUrl':
          return 'https://accounts.example.com/authorize?client_id=app';
        case 'isSignedIn':
          return false;
        case 'getAccessToken':
          return 'mock-access-token';
        case 'getUserProfile':
          return <Object?, Object?>{'id': 'user-1', 'isReadOnly': false, 'attributes': <Object?, Object?>{}};
        default:
          return null;
      }
    });
    client = ThunderIDClient();
  });

  tearDown(() {
    client.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  List<String> calls() => [for (final call in log) call.method];

  group('ThunderIDConfig.baseUrl', () {
    test('is optional and is left out of the channel arguments when not set', () {
      expect(_discoveryOnly.baseUrl, isNull);
      expect(_discoveryOnly.hasBaseUrl, isFalse);
      final map = _discoveryOnly.toMap();
      expect(map.containsKey('baseUrl'), isFalse);
      expect(map['wellKnown'], _wellKnown);
    });

    test('counts a blank value as left out', () {
      const config = ThunderIDConfig(baseUrl: '  ', endpoints: EndpointsConfig(wellKnown: _wellKnown));
      expect(config.hasBaseUrl, isFalse);
      expect(config.toMap().containsKey('baseUrl'), isFalse);
    });

    test('is still sent when set', () {
      const config = ThunderIDConfig(baseUrl: 'https://localhost:8090');
      expect(config.hasBaseUrl, isTrue);
      expect(config.toMap()['baseUrl'], 'https://localhost:8090');
    });
  });

  group('initialize', () {
    test('fails before the native SDK is called with neither baseUrl nor endpoints.wellKnown', () async {
      for (final config in const [
        ThunderIDConfig(clientId: 'app'),
        ThunderIDConfig(clientId: 'app', baseUrl: ''),
        ThunderIDConfig(clientId: 'app', endpoints: EndpointsConfig(wellKnown: ' ')),
      ]) {
        await expectLater(
          client.initialize(config),
          _invalidConfiguration(allOf(contains('baseUrl'), contains('endpoints.wellKnown'))),
        );
      }
      expect(log, isEmpty);
      // The failed attempt leaves the client uninitialized.
      expect(
        () => client.isSignedIn(),
        throwsA(isA<IAMException>().having((e) => e.code, 'code', ThunderIDErrorCode.sdkNotInitialized)),
      );
    });

    test('succeeds with an HTTPS endpoints.wellKnown and no baseUrl, and redirect sign-in is delegated', () async {
      expect(await client.initialize(_discoveryOnly), isTrue);

      final args = log.single.arguments as Map<Object?, Object?>;
      expect(log.single.method, 'initialize');
      expect(args.containsKey('baseUrl'), isFalse);
      expect(args['wellKnown'], _wellKnown);

      expect(await client.buildSignInUrl(), 'https://accounts.example.com/authorize?client_id=app');
      expect(await client.isSignedIn(), isFalse);
      expect(await client.getAccessToken(), 'mock-access-token');
      expect(calls(), ['initialize', 'buildSignInUrl', 'isSignedIn', 'getAccessToken']);
    });

    test('refuses an endpoints.wellKnown that is not HTTPS when there is no baseUrl', () async {
      for (final wellKnown in const [
        'http://accounts.example.com/.well-known/openid-configuration',
        '/.well-known/openid-configuration',
        'not a url',
      ]) {
        await expectLater(
          client.initialize(ThunderIDConfig(endpoints: EndpointsConfig(wellKnown: wellKnown))),
          _invalidConfiguration(contains('endpoints.wellKnown')),
        );
      }
      expect(log, isEmpty);
    });

    test('accepts a plain HTTP endpoints.wellKnown on a loopback address', () async {
      const config = ThunderIDConfig(
        endpoints: EndpointsConfig(wellKnown: 'http://localhost:8080/.well-known/openid-configuration'),
      );
      expect(await client.initialize(config), isTrue);
    });

    test('still requires baseUrl when sign-in runs on a backend', () async {
      const config = ThunderIDConfig(
        afterSignInUrl: 'com.example.app://callback',
        endpoints: EndpointsConfig(
          wellKnown: _wellKnown,
          backend: BackendEndpoints(),
        ),
      );
      expect(() => resolveBackendEndpoints(config), _invalidConfiguration(contains('baseUrl must be an HTTPS URL')));
      await expectLater(client.initialize(config), _invalidConfiguration(contains('baseUrl must be an HTTPS URL')));
      expect(log, isEmpty);
    });
  });

  group('operations that address the ThunderID server by baseUrl', () {
    const payload = EmbeddedSignInPayload(actionId: 'submit');
    const request = EmbeddedFlowRequestConfig(applicationId: 'app', flowType: FlowType.authentication);

    test('fail with a configuration error without reaching the native SDK', () async {
      await client.initialize(_discoveryOnly);
      log.clear();

      final operations = <String, Future<Object?> Function()>{
        'signIn': () => client.signIn(payload: payload, request: request),
        'signUp': () => client.signUp(),
        'continueFederatedAuth': () => client.continueFederatedAuth(
              actionId: 'google',
              redirectUrl: 'https://idp.example.com/authorize',
              applicationId: 'app',
            ),
        'getUserProfile': () => client.getUserProfile(),
        'getUserSchema': () => client.getUserSchema(),
        'getUserMeta': () => client.getUserMeta(),
        'updateUserProfile': () => client.updateUserProfile(const {'email': 'ada@example.com'}),
        'updateUserCredentials': () => client.updateUserCredentials(newValue: 'x'),
        'verifyAttribute': () => client.verifyAttribute(attribute: 'email'),
        'getMeAgents': () => client.getMeAgents(),
        'getMeAgent': () => client.getMeAgent('agent-1'),
        'deleteMeAgent': () => client.deleteMeAgent('agent-1'),
        'suspendMeAgent': () => client.suspendMeAgent('agent-1'),
        'unsuspendMeAgent': () => client.unsuspendMeAgent('agent-1'),
        'suspendAllMeAgents': () => client.suspendAllMeAgents(),
        'getFlowMeta': () => client.getFlowMeta('app'),
      };
      for (final entry in operations.entries) {
        await expectLater(
          entry.value(),
          _invalidConfiguration(allOf(contains('baseUrl'), contains('endpoints.wellKnown'))),
          reason: entry.key,
        );
      }
      expect(log, isEmpty);
      expect(client.isLoading(), isFalse);
    });

    test('run once reInitialize supplies a baseUrl', () async {
      await client.initialize(_discoveryOnly);
      await client.reInitialize(baseUrl: 'https://localhost:8090');
      final profile = await client.getUserProfile();
      expect(profile.id, 'user-1');
    });

    test('are unaffected when baseUrl is set', () async {
      await client.initialize(const ThunderIDConfig(baseUrl: 'https://localhost:8090'));
      await client.getUserProfile();
      expect(calls(), ['initialize', 'getUserProfile']);
    });
  });

  group('management without a baseUrl', () {
    late List<ManagementRequest> requests;

    Future<ManagementResponse> fetcher(ManagementRequest request) async {
      requests.add(request);
      return const ManagementResponse(statusCode: 200, statusText: 'OK', body: '{}');
    }

    setUp(() => requests = []);

    test('a collection with no URL of its own fails without sending a request', () async {
      final management = ThunderIDManagementClient(fetcher: fetcher);
      await expectLater(management.getUsers(), _invalidConfiguration(contains('baseUrl')));
      await expectLater(management.getOrganizationUnits(), _invalidConfiguration(contains('baseUrl')));
      await expectLater(management.previewCimdDocument('https://app.example.com/cimd'), _invalidConfiguration());
      expect(requests, isEmpty);
    });

    test('server-addressed flows fail without sending a request', () async {
      final management = ThunderIDManagementClient(
        endpoints: const {ManagementEndpointKeys.users: 'https://api.example.com/users'},
        fetcher: fetcher,
      );
      await expectLater(
        management.resolveAdministrationFlowId('userDeleteFlow', action: 'deleteUser'),
        _invalidConfiguration(contains('baseUrl')),
      );
      await expectLater(
        management.sendUserAttributeVerification('user-1', 'email'),
        _invalidConfiguration(contains('baseUrl')),
      );
      await expectLater(management.suspendUser('user-1'), _invalidConfiguration(contains('baseUrl')));
      expect(requests, isEmpty);
    });

    test('a collection URL from endpoints or from the call is still used', () async {
      final management = ThunderIDManagementClient(
        endpoints: const {ManagementEndpointKeys.users: 'https://api.example.com/users'},
        fetcher: fetcher,
      );
      await management.getUsers();
      await management.getGroups(url: 'https://api.example.com/groups');
      expect(requests[0].url.toString(), startsWith('https://api.example.com/users'));
      expect(requests[1].url.toString(), startsWith('https://api.example.com/groups'));
    });

    test('the client hands management no baseUrl and sends nothing for a default collection', () async {
      await client.initialize(
        ThunderIDConfig(
          endpoints: const EndpointsConfig(wellKnown: _wellKnown),
          http: ThunderIDHttpConfig(fetcher: fetcher),
        ),
      );
      expect(client.management.baseUrl, isNull);
      await expectLater(client.management.getUsers(), _invalidConfiguration(contains('baseUrl')));
      expect(requests, isEmpty);
    });
  });

  group('telemetry without a baseUrl', () {
    test('starts, sends events, and attaches no token of the app', () async {
      final sent = <Map<String, String>>[];
      var tokenReads = 0;
      final telemetry = ClientTelemetry.create(
        const TelemetryConfig(endpoint: 'https://telemetry.example.com/events', format: TelemetryFormat.json),
        baseUrl: null,
        backend: false,
        allowLoopback: false,
        transport: (method, url, headers, body) async {
          sent.add(headers);
          return const HttpResponseData(statusCode: 204);
        },
        accessToken: () async {
          tokenReads++;
          return 'app-token';
        },
        currentUser: () async => null,
        store: (read: (key) async => null, write: (key, value) async {}),
      )!;
      telemetry.telemetry.track('item.a');
      await telemetry.telemetry.flush();
      expect(sent, hasLength(1));
      expect(sent.single.containsKey('Authorization'), isFalse);
      expect(tokenReads, 0);
      await telemetry.telemetry.dispose();
    });

    test('does not stop the client from initializing', () async {
      const config = ThunderIDConfig(
        endpoints: EndpointsConfig(wellKnown: _wellKnown),
        telemetry: TelemetryConfig(endpoint: 'https://telemetry.example.com/events'),
      );
      expect(await client.initialize(config), isTrue);
    });
  });
}
