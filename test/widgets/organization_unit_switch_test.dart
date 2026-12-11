// Copyright 2026 The ThunderID Authors
// SPDX-License-Identifier: Apache-2.0

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thunderid_flutter/src/widgets/admin/internal/admin_connected.dart';
import 'package:thunderid_flutter/thunderid_flutter.dart';

const _channel = MethodChannel('dev.thunderid/sdk');
const _config = ThunderIDConfig(baseUrl: 'https://localhost:8090', clientId: 'client-1');

Map<String, Object?> _profile(String unitName) => {
      'id': 'user-1',
      'isReadOnly': false,
      'attributes': {'unitName': unitName},
    };

/// Counts the management resources it was bound to, so a test can see it rebind.
class _Bound extends StatefulWidget {
  final List<ManagementResources> binds;

  const _Bound(this.binds);

  @override
  State<_Bound> createState() => _BoundState();
}

class _BoundState extends AdminConnectedState<_Bound> {
  @override
  void bind(ManagementResources resources) => widget.binds.add(resources);

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  late List<Completer<Object?>> profileReads;
  late List<MethodCall> calls;
  late Future<Object?> Function() getUser;
  late Future<Object?> Function() switchUnit;
  late bool signedIn;

  setUp(() {
    signedIn = true;
    profileReads = [];
    calls = [];
    getUser = () => Future.value({'sub': 'user-1', 'ouId': 'ou-1'});
    switchUnit = () => Future.value({
          'status': 'switched',
          'user': {'sub': 'user-1', 'ouId': 'ou-2'},
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          return Future.value(true);
        case 'isSignedIn':
          return Future.value(signedIn);
        case 'getUser':
          return getUser();
        case 'getUserProfile':
          final read = Completer<Object?>();
          profileReads.add(read);
          return read.future;
        case 'switchOrganizationUnit':
          return switchUnit();
        default:
          return Future.value();
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  testWidgets('a switch replaces the user and drops a profile read from the previous unit', (tester) async {
    final key = GlobalKey<ThunderIDState>();
    await tester.pumpWidget(ThunderIDProvider(key: key, config: _config, child: const SizedBox()));
    await tester.pumpAndSettle();
    final state = key.currentState!;
    expect(profileReads, hasLength(1));

    final result = await state.switchOrganizationUnit('ou-2');
    await tester.pump();

    expect(result, isA<OrganizationUnitSwitched>());
    expect(state.user!.claims['ouId'], 'ou-2');
    expect(profileReads, hasLength(2));

    // The read started before the switch answers late, with the previous unit's attributes.
    profileReads[0].complete(_profile('Unit 1'));
    await tester.pump();
    expect(state.user!.claims['unitName'], isNull);
    expect(calls.where((c) => c.method == 'setCachedUser'), isEmpty);

    profileReads[1].complete(_profile('Unit 2'));
    await tester.pump();
    expect(state.user!.claims['unitName'], 'Unit 2');
    expect(state.user!.claims['ouId'], 'ou-2');
    expect(calls.where((c) => c.method == 'setCachedUser'), hasLength(1));
  });

  testWidgets('a refresh that overlaps a switch does not bring back the previous unit\'s user', (tester) async {
    final key = GlobalKey<ThunderIDState>();
    await tester.pumpWidget(ThunderIDProvider(key: key, config: _config, child: const SizedBox()));
    await tester.pumpAndSettle();
    final state = key.currentState!;

    final staleRead = Completer<Object?>();
    getUser = () => staleRead.future;
    final refreshing = state.refresh();
    await tester.pump();

    await state.switchOrganizationUnit('ou-2');
    await tester.pump();
    expect(state.user!.claims['ouId'], 'ou-2');

    staleRead.complete({'sub': 'user-1', 'ouId': 'ou-1'});
    await refreshing;
    await tester.pump();
    expect(state.user!.claims['ouId'], 'ou-2');
    expect(state.isLoading, false);
  });

  testWidgets('a switch starts the management state over and mounted components bind again', (tester) async {
    final key = GlobalKey<ThunderIDState>();
    final binds = <ManagementResources>[];
    await tester.pumpWidget(ThunderIDProvider(key: key, config: _config, child: _Bound(binds)));
    await tester.pumpAndSettle();
    final state = key.currentState!;
    final before = state.managementResources;
    final personalBefore = state.personalAgentResources;
    expect(binds, [before]);

    await state.switchOrganizationUnit('ou-2');
    await tester.pump();

    expect(state.managementResources, isNot(same(before)));
    expect(state.personalAgentResources, isNot(same(personalBefore)));
    expect(binds, hasLength(2));
    expect(binds.last, same(state.managementResources));

    // A rebuild that does not move the session keeps what is bound.
    state.setLocale('en-US');
    await tester.pump();
    expect(binds, hasLength(2));
  });

  testWidgets('a failed switch that left the session in another unit is picked up', (tester) async {
    final key = GlobalKey<ThunderIDState>();
    final binds = <ManagementResources>[];
    await tester.pumpWidget(ThunderIDProvider(key: key, config: _config, child: _Bound(binds)));
    await tester.pumpAndSettle();
    final state = key.currentState!;

    switchUnit = () => Future.error(PlatformException(code: 'NETWORK_ERROR', message: 'read failed'));
    getUser = () => Future.value({'sub': 'user-1', 'ouId': 'ou-2'});

    await expectLater(state.switchOrganizationUnit('ou-2'), throwsA(isA<Exception>()));
    await tester.pump();

    expect(state.user!.claims['ouId'], 'ou-2');
    expect(binds, hasLength(2));
  });

  testWidgets('a failed switch that left the session where it was changes nothing', (tester) async {
    final key = GlobalKey<ThunderIDState>();
    final binds = <ManagementResources>[];
    await tester.pumpWidget(ThunderIDProvider(key: key, config: _config, child: _Bound(binds)));
    await tester.pumpAndSettle();
    final state = key.currentState!;
    final before = state.managementResources;

    switchUnit = () => Future.error(PlatformException(code: 'OU_UNAVAILABLE', message: 'refused'));

    await expectLater(state.switchOrganizationUnit('ou-2'), throwsA(isA<Exception>()));
    await tester.pump();

    expect(state.user!.claims['ouId'], 'ou-1');
    expect(state.managementResources, same(before));
    expect(binds, hasLength(1));
  });

  testWidgets('a sign-out or a change of user starts the management state over', (tester) async {
    final key = GlobalKey<ThunderIDState>();
    final binds = <ManagementResources>[];
    await tester.pumpWidget(ThunderIDProvider(key: key, config: _config, child: _Bound(binds)));
    await tester.pumpAndSettle();
    final state = key.currentState!;
    final passkeysBefore = state.passkeyResources;
    expect(binds, hasLength(1));

    // The same user read again keeps what is bound.
    await state.refresh();
    await tester.pump();
    expect(binds, hasLength(1));

    signedIn = false;
    await state.refresh();
    await tester.pump();
    expect(state.isSignedIn, isFalse);
    expect(binds, hasLength(2));
    expect(state.passkeyResources, isNot(same(passkeysBefore)));

    signedIn = true;
    getUser = () => Future.value({'sub': 'user-2', 'ouId': 'ou-1'});
    await state.refresh();
    await tester.pump();
    expect(state.user!.sub, 'user-2');
    expect(binds, hasLength(3));
    expect(binds.last, same(state.managementResources));
  });
}
