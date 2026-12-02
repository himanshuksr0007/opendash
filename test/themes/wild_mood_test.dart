import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opendash/models/vehicle_data.dart';
import 'package:opendash/providers/mock_provider.dart';
import 'package:opendash/state/theme_state.dart';
import 'package:opendash/themes/engine/core_kit.dart';
import 'package:opendash/themes/engine/theme_api.dart' show AssetBackground;
import 'package:opendash/themes/registry.dart';
import 'package:opendash/themes/wild_mood/wild_mood.dart';

import '../conformance/support.dart';

void main() {
  setUpAll(loadDashFonts);

  const wild = WildMood();
  Finder key(String id) => find.byKey(ValueKey(id));

  testWidgets(
    'registers a skin with live ride data and dedicated signal slots',
    (tester) async {
      expect(themeById(wild.id), isA<WildMood>());
      final dash = await Dash.boot(tester, profiles.first, theme: wild);
      dash.vehicle
        ..setVehicleState(VehicleState.ready)
        ..setSpeed(36)
        ..setBattery(84)
        ..setHillHold(true)
        ..setHighBeam(true)
        ..setPositionLight(true)
        ..setTurnLeft(true);
      await dash.settle();

      expect(tester.widget<Text>(key('wild-speed')).data, '36');
      expect(key('footer-hill-hold'), findsOneWidget);
      expect(key('footer-high-beam'), findsOneWidget);
      expect(key('footer-drl'), findsOneWidget);
      final beam = expectLamp('footer-high-beam', 'high-beam', tester);
      final drl = expectLamp('footer-drl', 'drl', tester);
      expect(
        tester.getRect(drl).height / tester.getRect(beam).height,
        closeTo(1.2, 0.01),
      );
      expectFooter(tester, dash, trunk: false);
      expect(
        dash.overlaps([
          'wild-battery',
          'footer-hill-hold',
          'footer-high-beam',
          'footer-drl',
          'turn-left',
          'wild-drive-mode',
          'turn-right',
        ]),
        isEmpty,
      );

      await tester.tap(key('wild-battery'));
      await dash.settle();
      expect(
        find.descendant(
          of: key('wild-battery'),
          matching: find.textContaining('km'),
        ),
        findsOneWidget,
      );
      dash.vehicle
        ..setHighBeam(false)
        ..setLowBeam(true);
      await dash.settle();
      expectLamp('footer-low-beam', 'low-beam', tester);
      expect(key('footer-high-beam'), findsNothing);
      dash.vehicle.setConnected(false);
      await dash.settle();
      expect(tester.widget<Text>(key('wild-speed')).data, '—');
      expect(key('footer-low-beam'), findsNothing);
    },
  );

  testWidgets('Trunk works in Park and stays hidden in every drive mode', (
    tester,
  ) async {
    final dash = await Dash.boot(tester, profiles.first, theme: wild);
    dash.vehicle.setVehicleState(VehicleState.parked);
    await dash.settle();
    final trunkSlot = dash.rect('dash-trunk');
    expect(trunkSlot, isNotNull);
    expect(trunkSlot!.bottom, closeTo(768, 0.5));
    expectFooter(tester, dash, trunk: true);
    expect(key('apps-swipe-zone'), findsOneWidget);
    expect(key('apps-swipe-grabber'), findsNothing);
    expect(key('wild-drive-mode'), findsNothing);
    await tester.tap(key('dash-trunk'));
    await dash.settle();
    expect(dash.container.read(vehicleProvider).trunkOpen, isTrue);

    dash.vehicle.setVehicleState(VehicleState.ready);
    for (final mode in DriveMode.values) {
      dash.vehicle.setDriveMode(mode);
      await dash.settle();
      expectFooter(tester, dash, trunk: false);
      final label = tester.widget<Text>(key('wild-drive-mode'));
      expect(label.data, mode.label);
      expect(label.style!.fontSize, 31.25);
      expect(label.style!.color, const Color(0xFFFFFFFF));
      final center = dash.rect('wild-drive-mode')!.center;
      expect((center - trunkSlot.center).distance, lessThan(0.5));
    }
    dash.vehicle.setSpeed(36);
    await dash.settle();
    expectFooter(tester, dash, trunk: false);

    dash.vehicle
      ..setSpeed(0)
      ..setVehicleState(VehicleState.parked);
    await dash.settle();
    expectFooter(tester, dash, trunk: true);
    final parkedSlot = dash.rect('dash-trunk')!;
    expect((parkedSlot.topLeft - trunkSlot.topLeft).distance, lessThan(0.5));
    expect(
      (parkedSlot.bottomRight - trunkSlot.bottomRight).distance,
      lessThan(0.5),
    );
    expect(key('wild-drive-mode'), findsNothing);
  });

  testWidgets('charging keeps the day background and core status controls', (
    tester,
  ) async {
    final dash = await Dash.boot(tester, profiles.first, theme: wild);
    dash.container.read(themeProvider.notifier).setTheme(WildMood.day);
    await dash.settle();
    AssetBackground ground() {
      final layer = find.byType(BackgroundLayer);
      final image = tester.widget<Image>(
        find.descendant(of: layer, matching: find.byType(Image)),
      );
      expect(image.fit, BoxFit.fill, reason: 'all corner leaves stay in frame');
      expect(
        (image.image as AssetImage).assetName,
        'assets/themes/wild/foliage.png',
      );
      return tester.widget<BackgroundLayer>(layer).spec as AssetBackground;
    }

    final rideGround = ground();
    final motorY = dash.rect('wild-value-MOTOR')!.center.dy;
    final torqueY = dash.rect('wild-value-TORQUE')!.center.dy;
    final rideBattery = find
        .descendant(of: key('wild-cluster'), matching: find.byType(Image))
        .evaluate()
        .map((e) => e.widget)
        .whereType<Image>()
        .singleWhere(
          (image) =>
              (image.image as AssetImage).assetName ==
              'assets/themes/wild/battery.png',
        );
    expect(rideBattery.width, 45);

    dash.vehicle
      ..setBattery(54)
      ..setCharging(true);
    await dash.settle();
    expect(tester.widget<Text>(key('wild-charge-soc')).data, '54%');
    expect(
      dash.rect('wild-value-CHARGING POWER')!.center.dy,
      closeTo(motorY, 1),
    );
    expect(
      dash.rect('wild-value-BATTERY TEMP')!.center.dy,
      closeTo(torqueY, 2),
    );
    final chargeBattery = find
        .descendant(of: key('wild-charging'), matching: find.byType(Image))
        .evaluate()
        .map((e) => e.widget)
        .whereType<Image>()
        .singleWhere(
          (image) =>
              (image.image as AssetImage).assetName ==
              'assets/themes/wild/battery.png',
        );
    expect(chargeBattery.width, 45);
    expectFooter(tester, dash, trunk: true);
    expect(dash.container.read(shownThemeProvider), WildMood.day);
    final chargeGround = ground();
    expect(chargeGround.asset, rideGround.asset);
    expect(chargeGround.wash, rideGround.wash);
    expect(key('turn-left'), findsOneWidget);
    await tester.tap(key('dash-trunk'));
    await dash.settle();
    expect(dash.container.read(vehicleProvider).trunkOpen, isTrue);

    expect(find.text('Charge details'), findsNothing);
    dash.vehicle.setHotspot(true);
    await dash.settle();
    expectFooter(tester, dash, trunk: true);
    expect(ground().asset, rideGround.asset);
  });
}

Finder expectLamp(String id, String asset, WidgetTester tester) {
  final finder = find.descendant(
    of: find.byKey(ValueKey(id)),
    matching: find.byType(Image),
  );
  final image = tester.widget<Image>(finder);
  expect(
    (image.image as AssetImage).assetName,
    'assets/themes/wild/$asset.png',
  );
  return finder;
}

void expectFooter(WidgetTester tester, Dash dash, {required bool trunk}) {
  Finder key(String id) => find.byKey(ValueKey(id));
  expect(key('dash-trunk'), trunk ? findsOneWidget : findsNothing);
  expect(key('wild-centre-clock'), findsNothing);
  expect(key('status-bell'), findsNothing);
  final batteryIcon = expectLamp('wild-battery', 'battery', tester);
  expect(tester.widget<Image>(batteryIcon).width, 42.5);
  final bt = dash.rect('status-bt')!;
  final wifi = dash.rect('status-wifi')!;
  final battery = dash.rect('wild-battery')!;
  final status = dash.rect('status-clock')!;
  expect(battery.left, closeTo(83, 0.5));
  expect(battery.center.dy, closeTo(wifi.center.dy, 0.5));
  expect(status.center.dy, closeTo(bt.center.dy, 0.5));
  expect(status.left, greaterThanOrEqualTo(bt.right - 0.5));
  expect(status.right, closeTo(1234, 0.5));
  expect(dash.rect('turn-left')!.center.dx, closeTo(490, 0.5));
  expect(dash.rect('turn-right')!.center.dx, closeTo(788, 0.5));
  if (trunk) {
    expect(dash.rect('dash-trunk')!.bottom, closeTo(768, 0.5));
    expect(
      dash.overlaps([
        'dash-trunk',
        'status-apps',
        'status-settings',
        'status-wifi',
        'status-hotspot',
        'status-bt',
        'status-clock',
        'turn-left',
        'turn-right',
      ]),
      isEmpty,
    );
  }
  expect(key('status-strip-background'), findsNothing);
  for (final id in [
    'turn-left',
    'turn-right',
    'footer-hill-hold',
    'footer-high-beam',
    'footer-low-beam',
    'footer-drl',
  ]) {
    if (dash.rect(id) case final signal?) {
      expect(signal.center.dy, closeTo(status.center.dy, 0.5), reason: id);
    }
  }
}
