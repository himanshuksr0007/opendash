import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../models/vehicle_data.dart';
import '../../providers/mock_provider.dart';
import '../../screens/dashboard/dashboard_screen.dart' show StateWordmark, dialMarkFor;
import '../../screens/apps/app_icons.dart';
import '../../state/active_theme.dart';
import '../../state/apps_state.dart';
import '../../state/shortcut_key.dart';
import '../../state/last_known.dart';
import '../../state/media_state.dart' show volumeOverlayProvider;
import '../../state/format_settings.dart';
import '../../state/riding_lockout.dart';
import '../../state/theme_state.dart';
import '../../state/whats_new.dart' show whatsNewReturnProvider;
import '../../state/widget_panel_state.dart' show clusterPageRequestProvider;
import '../../widgets/overlays/whats_new_card.dart' show whatsNewReturnAtProvider;
import '../../theme/colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/controls/resume_projection_chip.dart';
import '../../widgets/controls/trunk_button.dart';
import '../../widgets/controls/edge_swipe.dart' show SwipeRead;
import '../../widgets/debug/bookmark_gesture.dart';
import '../../widgets/gauges/power_bar.dart';
import '../../widgets/gauges/speed_dial.dart';
import '../../widgets/indicators/mode_ladder.dart';
import '../../widgets/indicators/trip_strip.dart';
import '../../widgets/overlays/alert_overlay.dart';
import '../../widgets/overlays/call_overlay.dart';
import '../../widgets/panel/widget_panel.dart';
import '../../widgets/panel/performance_page.dart' show powerFraction, rpmText, torqueMaxFor;
import '../../widgets/panel/trip_stats_page.dart' show modeBars, shownEfficiency;
import '../../models/charge_session.dart';
import '../../screens/charging/charging_screen.dart' show chargeEta, chargeHistoryDate, chargeLabel, chargeMinutesTo80, chargeMinutesToFull;
import '../../services/trusted_clock.dart';
import '../../state/charge_energy_state.dart';
import '../../state/energy_used_state.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, PointerDeviceKind;
import '../../widgets/overlays/nav_bar.dart' show TurnIcon, turnKindFor;
import '../../models/app_catalog.dart';
import '../../state/range_readout.dart';
import '../../state/settings_state.dart';
import '../../state/toast_state.dart';
import '../../theme/typography.dart';
import '../../util/format.dart';
import 'package:flutter/services.dart';
import '../../widgets/status_bar/status_icons.dart' show AppsIcon;
import '../../services/analytics_logger.dart';
import 'theme_api.dart';

/// Core's side of [ClusterKit]. Not exported to themes.
class CoreKit implements ClusterKit {
  CoreKit(this.palette, {BackgroundSpec? ground}) : ground = ground ?? BackgroundSpec.solid(palette.ink);

  @override
  final DashPalette palette;

  @override
  final BackgroundSpec ground;

  /// The core controls this cluster placed, for the reachability checks.
  final placed = <String>{};

  @override
  ClassicParts get classic {
    placed.add('classic');
    return const _ClassicParts();
  }

  static Size _floor(Size s) => Size(math.max(s.width, DashTouch.min), math.max(s.height, DashTouch.min));

  @override
  Widget appsKey({Size size = const Size(DashTouch.min, DashTouch.min), ControlStyle? style}) {
    placed.add('appsKey');
    return _AppsKey(size: _floor(size), style: style ?? const ControlStyle());
  }

  Widget _read<T>(String slot, ProviderListenable<T> source, Widget Function(BuildContext, T) b) {
    placed.add(slot);
    return Consumer(builder: (context, ref, _) => b(context, ref.watch(source)));
  }

  @override
  Widget hero(Widget Function(BuildContext, HeroView) builder) => _read('hero', heroViewProvider, builder);
  @override
  Widget entrance(Widget Function(BuildContext, double t) builder) {
    placed.add('entrance');
    return _Entrance(builder);
  }
  @override
  Widget power(Widget Function(BuildContext, PowerView) builder) => _read('power', powerViewProvider, builder);
  @override
  Widget mode(Widget Function(BuildContext, ModeView) builder) => _read('mode', modeViewProvider, builder);
  @override
  Widget battery(Widget Function(BuildContext, BatteryView) builder) => _read('battery', batteryViewProvider, builder);
  @override
  Widget range(Widget Function(BuildContext, RangeView) builder) => _read('range', rangeViewProvider, builder);
  @override
  Widget clock(Widget Function(BuildContext, String) builder) =>
      ClockGestures(child: _read('clock', vehicleProvider.select((v) => v.time), builder));
  @override
  Widget ride(Widget Function(BuildContext, RideView) builder) => _read('ride', rideViewProvider, builder);
  @override
  Widget nav(Widget Function(BuildContext, NavView) builder) => _read('nav', navViewProvider, builder);
  @override
  Widget media(Widget Function(BuildContext, MediaView) builder) => _read('media', mediaViewProvider, builder);

  @override
  Widget alertShift(Widget Function(BuildContext, double) builder) =>
      Consumer(builder: (context, ref, _) => builder(context, ref.watch(alertBannerShiftProvider) + ref.watch(callBarShiftProvider)));

  @override
  Widget look(Widget Function(BuildContext, DashPalette, Color) builder) =>
      Consumer(builder: (context, ref, _) => builder(context, ref.watch(uiThemeProvider), ref.watch(accentProvider)));

  @override
  Widget modeBadge(Widget Function(BuildContext, ModeView, bool) draw) {
    placed.add('mode');
    return _ModeBadge(draw: draw);
  }

  @override
  Widget modePicker({required Size size, RowShape shape = RowShape.rounded, ControlStyle? style}) =>
      _ModePicker(size: size, shape: shape, style: style ?? const ControlStyle());

  @override
  Widget tripReset(Widget Function(BuildContext, bool) draw) => _TripReset(draw: draw);

  @override
  Widget shortcutKey(Widget Function(BuildContext, Widget?) place, {Size size = const Size(DashTouch.min, DashTouch.min), ControlStyle? style}) {
    placed.add('shortcut');
    return Consumer(
      builder: (context, ref, _) {
        final app = ref.watch(shortcutAppProvider);
        return place(context, app == null ? null : _ShortcutKey(app: app, size: _floor(size), style: style ?? const ControlStyle()));
      },
    );
  }
  @override
  Widget settingsKey({Size size = const Size(DashTouch.min, DashTouch.min), ControlStyle? style}) => _LabelKey(
      id: 'settings-key', label: 'Settings', icon: Icons.tune_rounded, size: _floor(size), style: style ?? const ControlStyle(), kind: _KeyKind.settings);
  @override
  Widget trunkKey({Size size = const Size(DashTouch.min, DashTouch.min), ControlStyle? style}) {
    placed.add('trunk');
    return _LabelKey(id: 'dash-trunk', label: 'Trunk', icon: null, size: _floor(size), style: style ?? const ControlStyle(), kind: _KeyKind.trunk);
  }

  @override
  Widget mediaTransport({double keySize = DashTouch.min, ControlStyle? style, ControlStyle? primary}) {
    placed.add('media');
    return _Transport(size: math.max(keySize, DashTouch.min), style: style ?? const ControlStyle(), primary: primary ?? style ?? const ControlStyle());
  }

  @override
  Widget navClose({Size size = const Size(DashTouch.min, DashTouch.min), ControlStyle? style}) => _NavClose(size: _floor(size), style: style ?? const ControlStyle());

  @override
  Widget turnArrow(String instruction, {double size = 32, Color? color, Color? hole}) =>
      TurnIcon(kind: turnKindFor(instruction), size: size, color: color, hole: hole);

  @override
  Widget motor(Widget Function(BuildContext, MotorView) builder) => _read('motor', motorViewProvider, builder);
  @override
  Widget today(Widget Function(BuildContext, TodayView) builder) => _read('today', todayViewProvider, builder);
  @override
  Widget charging(Widget Function(BuildContext, ChargingView) builder) => _read('charging', chargingViewProvider, builder);
  @override
  Widget chargeHistory(Widget Function(BuildContext, List<ChargeRow>) builder) => _read('chargeHistory', chargeRowsProvider, builder);

  @override
  Widget pages({required String id, required Size size, required List<Widget> children, required Widget Function(BuildContext, bool) dot}) {
    placed.add('pages');
    return _Pages(id: id, size: size, pages: children, dot: dot);
  }

  @override
  Widget chargeLimitKey(Widget child) => _ChargeLimitKey(child: child);

  @override
  Widget volumeKey(Widget child) => _VolumeKey(child: child);
}

// ---------------------------------------------------------------- readouts

final heroViewProvider = Provider<HeroView>((ref) {
  final useMiles = ref.watch(useMilesProvider);
  final v = ref.watch(vehicleProvider.select((v) => (
        speed: v.speed,
        reverse: v.reverse,
        state: v.vehicleState,
        hold: v.hillHoldActive,
        stale: v.hhmisStale,
        connected: v.hhmisKnown,
        assist: v.parkAssist,
        cruise: v.cruiseMode == CruiseMode.active ? v.cruiseSetSpeed : null,
        peak: v.peaks.speedKmh,
      )));
  final unit = speedUnit(useMiles).toUpperCase();
  final dialMax = speedDialMax(v.peak, useMiles);
  final dial = v.stale ? 0.0 : (toDisplayDistanceD(v.speed.toDouble(), useMiles) / dialMax).clamp(0.0, 1.0);
  HeroView hero({required HeroKind kind, required String text, bool stale = false, StateWord? word, String? wordText}) =>
      HeroView(kind: kind, text: text, unit: unit, stale: stale, word: word, wordText: wordText, dial: dial, dialMax: dialMax,
          speed: stale || !v.connected ? null : toDisplayDistance(v.speed, useMiles));
  // A number or letter that stopped arriving must not look live, as
  // Classic's dial: a P, R or H from stale data is no more true than a speed.
  if (v.stale) return hero(kind: HeroKind.speed, text: '—', stale: true, word: StateWord.noData, wordText: 'NO DATA');
  // Reverse is a safety state and wins over everything else.
  if (v.reverse) return hero(kind: HeroKind.reverse, text: 'R', word: StateWord.reverse, wordText: 'REVERSE');
  if (v.speed == 0 && v.state == VehicleState.parked) {
    return hero(kind: HeroKind.park, text: 'P', word: StateWord.parked, wordText: 'PARKED');
  }
  if (v.speed == 0 && v.hold) return hero(kind: HeroKind.hold, text: 'H', word: StateWord.hillHold, wordText: 'HILL HOLD');
  final (StateWord? word, String? text) = switch (v) {
    _ when v.assist => (StateWord.parkAssist, 'PARK ASSIST'),
    (cruise: final int set, speed: _, reverse: _, state: _, hold: _, stale: _, connected: _, assist: _, peak: _) =>
      (StateWord.cruise, 'CRUISE ${toDisplayDistance(set, useMiles)}'),
    _ when v.speed == 0 && v.state == VehicleState.ready => (StateWord.ready, 'READY'),
    _ => (null, null),
  };
  return hero(kind: HeroKind.speed, text: '${toDisplayDistance(v.speed, useMiles)}', word: word, wordText: text);
});

/// The top of a theme's speed dial, in the rider's unit: the fastest this
/// scooter has gone (`ScooterPeaks.speedKmh`), never under 80 km/h so a
/// first ride does not fill the dial, rounded up to 20 for the ticks.
int speedDialMax(int peakKmh, bool useMiles) {
  final top = toDisplayDistanceD(math.max(peakKmh, 80).toDouble(), useMiles);
  return ((top / 20).ceil() * 20);
}

final powerViewProvider = Provider<PowerView>((ref) {
  final (power, maxPower, maxRegen, regenActive, limited) = ref.watch(vehicleProvider
      .select((v) => (v.power, powerBarMaxFor(v), regenBarMaxFor(v), v.regenActive, v.batteryAtLimit)));
  final f = powerFraction(power, maxPower: maxPower, maxRegen: maxRegen);
  return PowerView(kw: power, fraction: f, regen: f < 0 || regenActive, limited: limited && f >= 0 && !regenActive);
});

final modeViewProvider = Provider<ModeView>((ref) {
  final riding = ref.watch(ridingLockoutProvider);
  final v = ref.watch(vehicleProvider.select((v) => (
        mode: v.driveMode,
        charging: v.isCharging,
        reverse: v.reverse,
        motorOn: v.vehicleState.motorOn,
        custom: v.customRideActive,
        label: v.customRide.label,
      )));
  final changeable = v.motorOn && !v.reverse && !v.charging && !riding;
  if (v.charging) return const ModeView(kind: ModeKind.charging, label: 'CHARGING', changeable: false);
  if (v.reverse) return const ModeView(kind: ModeKind.reverse, label: 'REVERSE', changeable: false);
  if (!v.motorOn) return const ModeView(kind: ModeKind.parked, label: 'PARK', changeable: false);
  if (v.custom) return ModeView(kind: ModeKind.custom, label: v.label.toUpperCase(), changeable: changeable);
  return ModeView(kind: ModeKind.drive, label: v.mode.label, mode: v.mode, changeable: changeable);
});

// The last values seen fill in, marked, while the live ones have not come
// (`lib/state/last_known.dart`): presentation only, nothing decides on them.
final batteryViewProvider = Provider<BatteryView>((ref) {
  final (live, charging) = ref.watch(vehicleProvider.select((v) => (v.socKnown ? v.batterySoc : null, v.isCharging)));
  final soc = live ?? ref.watch(staleSocProvider);
  // Stock's BATTERY_LOW is SOC <= 20, as `DashColors.batteryFill`.
  final level = soc == null || soc > 20 ? Level.normal : (soc < 10 ? Level.critical : Level.warning);
  return BatteryView(soc: soc, level: level, charging: charging, seen: live == null && soc != null);
});

final rangeViewProvider = Provider<RangeView>((ref) {
  final r = ref.watch(rangeReadoutProvider);
  final useMiles = ref.watch(useMilesProvider);
  final km = r.shownKm ?? ref.watch(staleRangeProvider);
  return RangeView(
    value: km == null ? null : toDisplayDistance(km, useMiles),
    unit: distanceUnit(useMiles).toUpperCase(),
    approx: r.approx,
    limp: r.kind == RangeKind.limp,
    seen: r.shownKm == null && km != null,
  );
});

Level _tempLevel(int t, {required int warn, required int danger}) => t > danger ? Level.critical : (t > warn ? Level.warning : Level.normal);

final rideViewProvider = Provider<RideView>((ref) {
  final useMiles = ref.watch(useMilesProvider);
  final useF = ref.watch(useFahrenheitProvider);
  final staleOdo = ref.watch(staleOdometerProvider);
  final v = ref.watch(vehicleProvider.select((v) => (
        trip: v.tripMeter,
        odo: !v.hhmisBacked || v.odometer > 0 ? v.odometer : null,
        motor: v.motorTempKnown ? v.motorTemp : null,
        pack: v.batteryTempKnown ? v.batteryTemp : null,
        limits: v.thermalLimits,
      )));
  const adv = VehicleData.thermalAdvance;
  return RideView(
    trip: toDisplayDistanceD(v.trip, useMiles).toStringAsFixed(1),
    odo: switch (v.odo ?? staleOdo) {
      null => null,
      final km => groupThousands(toDisplayDistance(km, useMiles)),
    },
    odoSeen: v.odo == null && staleOdo != null,
    distanceUnit: distanceUnit(useMiles).toUpperCase(),
    motor: v.motor == null ? null : '${toDisplayTemp(v.motor!, useF)}',
    motorLevel: v.motor == null ? Level.normal : _tempLevel(v.motor!, warn: v.limits.motorWarn - adv, danger: v.limits.motorError),
    pack: v.pack == null ? null : '${toDisplayTemp(v.pack!, useF)}',
    packLevel: v.pack == null ? Level.normal : _tempLevel(v.pack!, warn: v.limits.cellWarn - adv, danger: v.limits.cellError),
    tempUnit: useF ? '°F' : '°C',
  );
});

final navViewProvider = Provider<NavView>((ref) {
  final n = ref.watch(vehicleProvider.select((v) => (v.navActive, v.nextTurnDirection, v.distanceToTurn, v.navTotalTime, v.navTotalDistance)));
  return NavView(active: n.$1, instruction: n.$2, distance: n.$3, time: n.$4, total: n.$5);
});

final mediaViewProvider = Provider<MediaView>((ref) {
  final m = ref.watch(vehicleProvider.select((v) => (
        playing: v.mediaPlaying,
        title: v.songTitle,
        artist: v.songArtist,
        bt: v.btConnected,
        position: v.mediaPosition,
        duration: v.mediaDuration,
      )));
  return MediaView(
    hasTrack: m.title.isNotEmpty,
    title: m.title.isNotEmpty ? m.title : (m.playing ? 'Playing' : 'No media'),
    subtitle: m.artist.isNotEmpty ? m.artist : (m.bt ? 'Phone media' : 'No phone connected'),
    playing: m.playing,
    progress: m.duration > 0 ? (m.position / m.duration).clamp(0.0, 1.0).toDouble() : 0,
  );
});

TempView _temp(int t, bool known, bool useF, {required int warn, required int danger}) =>
    known ? TempView('${toDisplayTemp(t, useF)}', _tempLevel(t, warn: warn - VehicleData.thermalAdvance, danger: danger)) : const TempView(null, Level.normal);

MotorView motorViewFor(VehicleData v, {required bool useF}) {
  final l = v.thermalLimits;
  return MotorView(
    torque: '${v.torque.round()}',
    torqueFraction: (v.torque / torqueMaxFor(v.peaks.torque)).clamp(0.0, 1.0).toDouble(),
    rpm: rpmText(v.rpm * VehicleData.rpmUnit),
    motor: _temp(v.motorTemp, v.motorTempKnown, useF, warn: l.motorWarn, danger: l.motorError),
    controller: _temp(v.mcuTemp, v.mcuTempKnown, useF, warn: l.mcuWarn, danger: l.mcuError),
    bms: _temp(v.pduTemp, v.pduTempKnown, useF, warn: l.pduWarn, danger: l.pduError),
    pack: _temp(v.batteryTemp, v.batteryTempKnown, useF, warn: l.cellWarn, danger: l.cellError),
    tempUnit: useF ? '°F' : '°C',
  );
}

final motorViewProvider = Provider<MotorView>((ref) {
  final useF = ref.watch(useFahrenheitProvider);
  return ref.watch(vehicleProvider.select((v) => motorViewFor(v, useF: useF)));
});

/// As the trip page: one decimal under 10.
String _modeDistance(double d) => d < 9.95 ? d.toStringAsFixed(1) : groupThousands(d.round());

TodayView todayViewFor(VehicleData v, {required double usedKwh, required bool useMiles}) {
  final day = toDisplayDistanceD(v.dailyDistance, useMiles);
  final eff = shownEfficiency(scooter: v.rideEfficiency, kwhToday: usedKwh, todayKm: v.dailyDistance);
  final unit = distanceUnit(useMiles).toUpperCase();
  return TodayView(
    rideDistance: toDisplayDistanceD(v.rideDistanceKm, useMiles).toStringAsFixed(1),
    distance: day.toStringAsFixed(day < 99.95 ? 1 : 0),
    top: '${toDisplayDistance(v.dailyTopSpeed, useMiles)}',
    average: '${toDisplayDistance(v.dailyAvgSpeed, useMiles)}',
    used: usedKwh.toStringAsFixed(2),
    regen: toDisplayDistanceD(v.regenRangeKm, useMiles).toStringAsFixed(1),
    efficiency: eff > 0 ? '${(useMiles ? eff * kmPerMile : eff).round()}' : null,
    modes: [
      for (final b in modeBars(v))
        ModeShare(
          label: b.label.toUpperCase(),
          mode: DriveMode.values.where((m) => m.name == b.key).firstOrNull,
          distance: _modeDistance(toDisplayDistanceD(b.km, useMiles)),
          fraction: b.fraction,
        ),
    ],
    distanceUnit: unit,
    speedUnit: speedUnit(useMiles).toUpperCase(),
    efficiencyUnit: 'WH/$unit',
  );
}

final todayViewProvider = Provider<TodayView>((ref) {
  final useMiles = ref.watch(useMilesProvider);
  final used = ref.watch(energyUsedProvider);
  return ref.watch(vehicleProvider.select((v) => todayViewFor(v, usedKwh: used, useMiles: useMiles)));
});

/// The same decisions as core's charging screen (`ChargingScreen`).
ChargingView chargingViewFor(VehicleData v, ChargeEnergyState e,
    {required bool useMiles, required bool useF, required bool use24, required DateTime now}) {
  final cs = v.chargingState;
  final stalled = cs == ChargingState.initializing || cs == ChargingState.notCharging || v.fcChargeIdle;
  final complete = v.chargingComplete;
  final charging = !complete && !stalled;
  String? at(int minutes) {
    final t = chargeEta(minutes, now, use24Hour: use24);
    return t == '—' ? null : t;
  }

  final l = v.thermalLimits;
  return ChargingView(
    stale: !v.hhmisKnown,
    soc: v.socKnown ? v.batterySoc : null,
    status: chargeLabel(v),
    charging: charging,
    complete: complete,
    notCharging: cs == ChargingState.notCharging,
    balancing: e.balancingActive && !stalled,
    charger: v.isHyperCharger ? ChargerKind.hyper : (v.isBoostCharger ? ChargerKind.boost : ChargerKind.standard),
    // Past 80 % HHMIS sends 0 minutes.
    to80At: charging && v.batterySoc < 80 ? at(chargeMinutesTo80(v)) : null,
    fullAt: charging ? at(chargeMinutesToFull(v)) : null,
    rateKw: charging && e.chargingPowerKw > 0 ? e.chargingPowerKw.toStringAsFixed(2) : null,
    addedKwh: e.currentKwh.toStringAsFixed(2),
    started: v.chargeStartTime.isEmpty ? null : v.chargeStartTime,
    pack: _temp(v.batteryTemp, v.batteryTempKnown, useF, warn: l.cellWarn, danger: l.cellError),
    tempUnit: useF ? '°F' : '°C',
    // Stock arms the limit on a hyper or boost charger only.
    limit: v.hyperCharging ? v.chargeLimit : null,
    ranges: [
      for (final (mode, km) in [(DriveMode.eco, v.rangeEco), (DriveMode.normal, v.rangeNormal), (DriveMode.sport, v.rangeSport), (DriveMode.hyper, v.rangeHyper)])
        // A mode this scooter does not have comes with no range.
        if (km > 0 || mode == DriveMode.eco) ModeRange(label: mode.label.toUpperCase(), mode: mode, value: '${toDisplayDistance(km, useMiles)}'),
      if ((v.customRide.enabled == true || v.customRideActive) && (v.customRide.rangeKm ?? 0) > 0)
        ModeRange(label: v.customRide.label.toUpperCase(), mode: null, value: '${toDisplayDistance(v.customRide.rangeKm!, useMiles)}'),
    ],
    distanceUnit: distanceUnit(useMiles).toUpperCase(),
  );
}

final chargingViewProvider = Provider<ChargingView>((ref) {
  final e = ref.watch(chargeEnergyProvider);
  final useMiles = ref.watch(useMilesProvider);
  final useF = ref.watch(useFahrenheitProvider);
  final use24 = ref.watch(use24HourProvider);
  // The vehicle clock ticks every minute, so the times move on.
  return ref.watch(vehicleProvider.select((v) => chargingViewFor(v, e, useMiles: useMiles, useF: useF, use24: use24, now: TrustedClock.wall())));
});

/// As core's charging screen lists them: the last five.
List<ChargeRow> chargeRowsFor(List<ChargeSessionSummary> history) => [
      for (final s in history.take(5))
        ChargeRow(date: chargeHistoryDate(s.timestamp), from: s.startSoc, to: s.endSoc, kwh: s.energyKwh.toStringAsFixed(2), minutes: s.durationMinutes),
    ];

final chargeRowsProvider = Provider<List<ChargeRow>>((ref) => chargeRowsFor(ref.watch(chargeEnergyProvider.select((e) => e.history))));

// ---------------------------------------------------------------- controls

/// Pages a theme draws, swiped as Classic's widget pages are; local to the
/// screen that shows them, so each showing starts on the first.
class _Pages extends ConsumerStatefulWidget {
  const _Pages({required this.id, required this.size, required this.pages, required this.dot});
  final String id;
  final Size size;
  final List<Widget> pages;
  final Widget Function(BuildContext, bool) dot;

  @override
  ConsumerState<_Pages> createState() => _PagesState();
}

class _PagesState extends ConsumerState<_Pages> {
  late final PageController _controller;

  /// The pages repeat both ways, as Classic's panel: a swipe past the last
  /// page lands on the first and one back from the first on the last.
  late final int _cycle = widget.pages.length * 1000;
  int _page = 0;

  // The finger on the pages, in their own pixels and by the events' clock,
  // and the page it went down on.
  int? _pointer;
  Offset _down = Offset.zero;
  Duration _downTime = Duration.zero;
  int _fromIndex = 0;

  int get _n => widget.pages.length;
  int get _index => _controller.hasClients ? (_controller.page ?? (_cycle + _page).toDouble()).round() : _cycle + _page;

  @override
  void initState() {
    super.initState();
    if (ref.read(clusterPageRequestProvider) case (final id, final page) when id == widget.id) {
      _page = page.clamp(0, _n - 1);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(clusterPageRequestProvider.notifier).taken();
      });
    }
    _controller = PageController(initialPage: _cycle + _page);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The nearest copy of [page] from where the view is now.
  void _goTo(int page) {
    if (!_controller.hasClients) return;
    final current = _index;
    final ahead = (page - current % _n) % _n;
    final target = ahead <= _n ~/ 2 ? current + ahead : current + ahead - _n;
    _controller.animateToPage(target, duration: DashMotion.normal, curve: Curves.easeOut);
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _down = e.localPosition;
    _downTime = e.timeStamp;
    _fromIndex = _index;
  }

  /// As Classic's panel (`WidgetPanel.turnFraction`): a fifth of the width,
  /// or a flick, turns the page; PageView alone wants half or a fling that
  /// the head unit rarely registers. Every sideways stroke is logged.
  void _onUp(PointerEvent e, {required bool cancelled}) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    final d = e.localPosition - _down;
    final read = SwipeRead(d.dx, d.dy, (e.timeStamp - _downTime).inMicroseconds / 1000);
    if (!read.isStroke) return;
    final width = widget.size.width;
    logEvent('ui', 'swipe_attempt', {
      'target': widget.id,
      'from': _page,
      'dx_fraction': (read.along / width * 100).round() / 100,
      'ms': read.ms.round(),
      'px_per_s': read.speed.round(),
      'cancelled': cancelled,
      'riding': ref.read(ridingLockoutProvider),
    });
    if (cancelled) return;
    final forward = read.along < 0;
    if (!read.reaches(width * WidgetPanel.turnFraction, direction: forward ? -1 : 1)) return;
    final target = _fromIndex + (forward ? 1 : -1);
    // After the page view's own end of the drag, which would settle back.
    scheduleMicrotask(() {
      if (!mounted || !_controller.hasClients) return;
      _controller.animateToPage(target, duration: DashMotion.normal, curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(clusterPageRequestProvider, (_, r) {
      if (r == null || r.$1 != widget.id) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(clusterPageRequestProvider.notifier).taken();
      });
      _goTo(r.$2.clamp(0, _n - 1));
    });
    final n = _n;
    return SizedBox.fromSize(
      size: widget.size,
      child: Column(
        children: [
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.stylus}, scrollbars: false),
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: _onDown,
                onPointerUp: (e) => _onUp(e, cancelled: false),
                onPointerCancel: (e) => _onUp(e, cancelled: true),
                child: PageView.builder(
                  key: ValueKey(widget.id),
                  controller: _controller,
                  // As the widget pages: the drag is anchored where the finger
                  // went down, so a short swipe turns the page.
                  dragStartBehavior: DragStartBehavior.down,
                  onPageChanged: (i) {
                    final p = i % n;
                    if (p == _page) return;
                    uiSwipe(widget.id, {'from': _page, 'to': p});
                    setState(() => _page = p);
                  },
                  itemBuilder: (context, i) => RepaintBoundary(child: widget.pages[i % n]),
                ),
              ),
            ),
          ),
          SizedBox(
            height: DashTouch.min,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < n; i++)
                  GestureDetector(
                    key: ValueKey('${widget.id}-dot-$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      uiTap('${widget.id}-dot', {'to': i, 'from': _page});
                      _goTo(i);
                    },
                    child: SizedBox.square(dimension: DashTouch.min, child: Center(child: widget.dot(context, i == _page))),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens core's charge-limit popup on a charger that stops at the limit.
class _ChargeLimitKey extends ConsumerWidget {
  const _ChargeLimitKey({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final armed = ref.watch(vehicleProvider.select((v) => v.hyperCharging));
    return GestureDetector(
      key: const ValueKey('charge-limit-key'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        uiTap('charge-limit-key', {'allowed': armed});
        if (armed) ref.read(chargeLimitPopupProvider.notifier).open();
      },
      child: ConstrainedBox(constraints: const BoxConstraints(minWidth: DashTouch.min, minHeight: DashTouch.min), child: child),
    );
  }
}

/// Opens core's volume overlay, which refuses on the move and while locked.
class _VolumeKey extends ConsumerWidget {
  const _VolumeKey({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GestureDetector(
        key: const ValueKey('volume-key'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          uiTap('volume-key', {'allowed': !ref.read(ridingLockoutProvider)});
          ref.read(volumeOverlayProvider.notifier).open();
        },
        child: ConstrainedBox(constraints: const BoxConstraints(minWidth: DashTouch.min, minHeight: DashTouch.min), child: child),
      );
}

/// Core's mode picker is open. Never outlives the stop it was opened at.
final modePickerOpenProvider = NotifierProvider<ModePickerOpen, bool>(ModePickerOpen.new);

class ModePickerOpen extends Notifier<bool> {
  @override
  bool build() {
    ref.listen(modeViewProvider.select((m) => m.changeable), (_, can) {
      if (!can) state = false;
    });
    return false;
  }

  void toggle() => state = !state;
  void close() => state = false;
}

class _ModeBadge extends ConsumerWidget {
  const _ModeBadge({required this.draw});
  final Widget Function(BuildContext, ModeView, bool) draw;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(modeViewProvider);
    final open = ref.watch(modePickerOpenProvider);
    final riding = ref.watch(ridingLockoutProvider);
    return GestureDetector(
      key: const ValueKey('mode-badge'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (riding) {
          uiTap('mode-badge', {'allowed': false, 'reason': 'riding'});
          return;
        }
        // On a scooter the mode is on the handlebar: no picker whose every
        // row could only say so, one toast as Classic's ladder gives.
        if (!ref.read(vehicleProvider.notifier).selectsDriveMode) {
          uiTap('mode-badge', {'allowed': false, 'reason': 'handlebar'});
          if (m.kind != ModeKind.charging) ref.read(toastProvider.notifier).show('Mode is on the handlebar switch');
          return;
        }
        if (!m.changeable) {
          uiTap('mode-badge', {'allowed': false, 'reason': m.kind.name});
          if (m.kind != ModeKind.charging) {
            ref.read(toastProvider.notifier).show(m.kind == ModeKind.reverse ? 'Leave reverse to change mode' : 'Modes change once the scooter is ready');
          }
          return;
        }
        uiTap('mode-badge', {'allowed': true, 'open': !open});
        ref.read(modePickerOpenProvider.notifier).toggle();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: DashTouch.min, minHeight: DashTouch.min),
        child: draw(context, m, open),
      ),
    );
  }
}

class _ModePicker extends ConsumerWidget {
  const _ModePicker({required this.size, required this.shape, required this.style});
  final Size size;
  final RowShape shape;
  final ControlStyle style;

  static const rows = [DriveMode.hyper, DriveMode.sport, DriveMode.normal, DriveMode.eco];
  static const gap = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(modePickerOpenProvider)) return const SizedBox.shrink();
    final p = ref.watch(uiThemeProvider);
    final v = ref.watch(vehicleProvider.select((v) => (mode: v.driveMode, available: v.modesAvailable, custom: v.customRideActive)));
    final rowHeight = math.max(DashTouch.min, (size.height - gap * (rows.length - 1)) / rows.length);
    return SizedBox(
      key: const ValueKey('mode-picker'),
      width: size.width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, m) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: gap),
            GestureDetector(
              key: ValueKey('mode-row-${m.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final available = m == v.mode || m.availableIn(v.available);
                if (!available) {
                  uiTap('mode-picker', {'mode': m.name, 'allowed': false, 'reason': 'unavailable'});
                  ref.read(toastProvider.notifier).show('${m.label} is not available right now', type: ToastType.warning);
                  return;
                }
                uiTap('mode-picker', {'mode': m.name, 'allowed': true});
                ref.read(vehicleProvider.notifier).selectDriveMode(m);
                ref.read(modePickerOpenProvider.notifier).close();
              },
              child: Opacity(
                opacity: m == v.mode || m.availableIn(v.available) ? 1 : 0.35,
                child: SizedBox(
                  width: size.width,
                  height: rowHeight,
                  child: CustomPaint(
                    painter: _RowPainter(
                      shape: shape,
                      fill: m == v.mode && !v.custom ? p.accentFor(m) : p.inkLift,
                      outline: m == v.mode && !v.custom ? null : p.accentFor(m),
                      radius: style.radius,
                    ),
                    child: Center(
                      child: Text(
                        m.label,
                        style: TextStyle(
                          fontFamily: style.fontFamily ?? DashText.family,
                          fontSize: math.min(rowHeight * 0.5, 44),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 3,
                          color: m == v.mode && !v.custom ? p.ink : p.accentFor(m),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RowPainter extends CustomPainter {
  _RowPainter({required this.shape, required this.fill, required this.outline, required this.radius});
  final RowShape shape;
  final Color fill;
  final Color? outline;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final lean = shape == RowShape.slanted ? (size.height * 0.29).clamp(0.0, size.width * 0.45) : 0.0;
    final path = shape == RowShape.slanted
        ? (Path()
          ..moveTo(lean, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width - lean, size.height)
          ..lineTo(0, size.height)
          ..close())
        : (Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius))));
    canvas.drawPath(path, Paint()..color = fill);
    if (outline != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = outline!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_RowPainter o) => o.fill != fill || o.outline != outline || o.shape != shape || o.radius != radius;
}

/// Resets the trip only at a stop, through core's confirmation.
class _TripReset extends ConsumerWidget {
  const _TripReset({required this.draw});
  final Widget Function(BuildContext, bool) draw;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final riding = ref.watch(ridingLockoutProvider);
    return GestureDetector(
      key: const ValueKey('trip-reset'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        uiTap('trip-reset', {'allowed': !riding});
        if (riding) return;
        ref.read(tripResetProvider.notifier).open();
      },
      child: ConstrainedBox(constraints: const BoxConstraints(minWidth: DashTouch.min, minHeight: DashTouch.control), child: draw(context, !riding)),
    );
  }
}

enum _KeyKind { settings, trunk }

class _LabelKey extends ConsumerWidget {
  const _LabelKey({required this.id, required this.label, required this.icon, required this.size, required this.style, required this.kind});
  final String id;
  final String label;
  final IconData? icon;
  final Size size;
  final ControlStyle style;
  final _KeyKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(uiThemeProvider);
    final riding = ref.watch(ridingLockoutProvider);
    final (locked, trunkKnown, trunkOpen) = ref.watch(vehicleProvider.select((v) => (v.locked, v.trunkStateKnown, v.trunkOpen && v.trunkStateKnown)));
    // Settings waits for a stop as the strip's gear does (Settings refuses
    // on the move itself). The trunk never on the move, and only once the
    // latch is known (the command is refused on the move in core as well).
    final (enabled, refusal) = switch (kind) {
      // Settings is no rider's business on the move: the key goes inert and
      // dim, with no toast to read (Classic's gear is not there at all).
      _KeyKind.settings => (!riding && !locked, null),
      _KeyKind.trunk => (!riding && trunkKnown, riding ? 'The trunk opens when the scooter is stopped' : null),
    };
    final open = kind == _KeyKind.trunk && trunkOpen;
    return GestureDetector(
      key: ValueKey(id),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        uiTap(id, {'allowed': enabled});
        if (!enabled) {
          if (refusal != null) ref.read(toastProvider.notifier).show(refusal);
          return;
        }
        switch (kind) {
          case _KeyKind.settings:
            ref.read(settingsScreenOpenProvider.notifier).open();
          case _KeyKind.trunk:
            ref.read(vehicleProvider.notifier).toggleTrunk();
        }
      },
      child: _KeyFace(
        enabled: enabled,
        size: size,
        style: style,
        fill: open ? p.warning.withValues(alpha: 0.2) : null,
        foreground: open ? p.warning : null,
        glyph: icon == null ? null : (color) => Icon(icon, size: 28, color: color),
        label: open ? 'Open' : label,
      ),
    );
  }
}

/// A labelled key in the theme's [ControlStyle]: a glyph, then the label on
/// one line.
class _KeyFace extends ConsumerWidget {
  const _KeyFace({required this.enabled, required this.size, required this.style, required this.glyph, required this.label, this.fill, this.foreground});
  final bool enabled;
  final Size size;
  final ControlStyle style;
  final Widget Function(Color)? glyph;
  final String label;
  final Color? fill;
  final Color? foreground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(uiThemeProvider);
    return _Dimmed(
      enabled: enabled,
      ground: _groundUnder(ref, style, p),
      builder: (dim) {
        final fg = dim(foreground ?? style.foreground ?? p.bone);
        return SizedBox(
          width: size.width,
          height: size.height,
          child: Padding(
            padding: style.faceInsets,
            child: Container(
              decoration: BoxDecoration(
                color: dim(fill ?? style.fill ?? p.inkLift),
                borderRadius: BorderRadius.circular(style.radius),
                border: style.border == null ? null : Border.all(color: dim(style.border!), width: 2),
              ),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((style.customGlyph ?? glyph) case final g?) ...[g(fg), const SizedBox(width: 8)],
                  Flexible(
                    child: Text(
                      style.upperCase ? label.toUpperCase() : label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: style.fontFamily ?? DashText.family,
                        fontSize: style.labelSize,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The solid colour right under a key that stands on core's background.
Color? _groundUnder(WidgetRef ref, ControlStyle style, DashPalette p) {
  if (!style.onGround) return null;
  return switch (ref.watch(activeSkinProvider).background(p)) {
    SolidBackground(:final color) => color,
    _ => null,
  };
}

/// A key at full strength, or standing back at 35 %. On a solid [ground]
/// each colour is blended toward it: an opaque colour is mixed with the
/// ground, a translucent one (only ever the bottom fill) has its alpha
/// scaled, which composites to the same pixels as an Opacity over the key.
/// Without a ground the key fades through an Opacity layer.
class _Dimmed extends StatelessWidget {
  const _Dimmed({required this.enabled, required this.ground, required this.builder});
  final bool enabled;
  final Color? ground;
  final Widget Function(Color Function(Color) dim) builder;

  static const _dimmed = 0.35;

  @override
  Widget build(BuildContext context) {
    final ground = this.ground;
    if (ground == null) {
      return AnimatedOpacity(opacity: enabled ? 1 : _dimmed, duration: DashMotion.fast, child: builder((c) => c));
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: enabled ? 1 : _dimmed),
      duration: DashMotion.fast,
      builder: (context, t, _) {
        if (t >= 1) return builder((c) => c);
        // The alpha an Opacity would composite with, so the dimmed key
        // matches it to the bit.
        final a = Color.getAlphaFromOpacity(t) / 255;
        return builder((c) => c.a >= 1 ? Color.lerp(ground, c, a)! : c.withValues(alpha: c.a * a));
      },
    );
  }
}

/// Whether the shortcut key may act now, and what the rider is told when it
/// may not. An app for the ride (`usableWhileRiding`: phone projection,
/// Maps) opens on the move, as from Apps; anything else waits for a stop.
/// Not installed, the key is the way to get it, which waits for a stop as
/// installs do. Nothing while locked.
({bool enabled, String? refusal}) shortcutGate(CatalogApp app, {required bool installed, required bool riding, required bool locked}) {
  if (locked) return (enabled: false, refusal: null);
  if (!installed) {
    return riding ? (enabled: false, refusal: "${app.name} isn't installed. Get it from Apps when stopped") : (enabled: true, refusal: null);
  }
  if (riding && !app.usableWhileRiding) return (enabled: false, refusal: '${app.name} opens when the scooter is stopped');
  return (enabled: true, refusal: null);
}

/// Classic's shortcut key, the trunk's twin.
const classicShortcutSize = Size(TrunkButton.width, TrunkButton.height);

/// The rider's shortcut: the gate, the log and the tap, around a theme's
/// labelled key or Classic's.
class _ShortcutKey extends ConsumerWidget {
  const _ShortcutKey({required this.app, required this.size, this.style, this.classic = false});
  final CatalogApp app;
  final Size size;
  final ControlStyle? style;
  final bool classic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final riding = ref.watch(ridingLockoutProvider);
    final locked = ref.watch(vehicleProvider.select((v) => v.locked));
    // Known before the tap: not installed, the key is the way to get it.
    final installed = ref.watch(appManagerProvider.select((m) => m[app.id]?.present ?? false));
    final (:enabled, :refusal) = shortcutGate(app, installed: installed, riding: riding, locked: locked);
    return GestureDetector(
      key: const ValueKey('shortcut-key'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        uiTap('shortcut-key', {'id': app.id, 'allowed': enabled, 'installed': installed});
        if (!enabled) {
          if (installed) logEvent('apps', 'launch_refused', {'id': app.id, 'reason': locked ? 'locked' : 'riding', 'from': 'shortcut_key'});
          if (refusal != null) ref.read(toastProvider.notifier).show(refusal);
          return;
        }
        final apps = ref.read(appManagerProvider.notifier);
        installed ? apps.launch(app) : apps.offerInstall(app, from: 'shortcut_key');
      },
      child: classic
          ? _ClassicShortcutFace(app: app, installed: installed, enabled: enabled, size: size)
          : _KeyFace(
              enabled: enabled,
              size: size,
              style: style!,
              glyph: (color) => installed ? AppIcon(app: app, color: color, size: 28) : Icon(Icons.download_rounded, size: 28, color: color),
              label: installed ? app.chipName : 'Get ${app.chipName}',
            ),
    );
  }
}

/// Classic's shortcut, the trunk's twin beside it: the app's mark over its
/// name in the trunk's type, or "Get" over the name while it is not
/// installed.
class _ClassicShortcutFace extends ConsumerWidget {
  const _ClassicShortcutFace({required this.app, required this.installed, required this.enabled, required this.size});
  final CatalogApp app;
  final bool installed;
  final bool enabled;
  final Size size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(uiThemeProvider);
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.35,
      duration: DashMotion.fast,
      child: Container(
        width: size.width,
        height: size.height,
        decoration: BoxDecoration(
          color: theme.slate.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(DashRadius.button),
          border: Border.all(color: theme.slate, width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            installed ? AppIcon(app: app, color: theme.bone, size: 32) : Icon(Icons.download_rounded, size: 26, color: theme.bone),
            SizedBox(height: installed ? 10 : 2),
            if (!installed) Text('Get', maxLines: 1, style: DashText.value(DashType.ridingLabel, color: theme.ash)),
            Text(app.chipName, maxLines: 1, style: DashText.value(DashType.ridingLabel, color: theme.bone)),
          ],
        ),
      ),
    );
  }
}

class _Transport extends ConsumerWidget {
  const _Transport({required this.size, required this.style, required this.primary});
  final double size;
  final ControlStyle style;
  final ControlStyle primary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(uiThemeProvider);
    final playing = ref.watch(vehicleProvider.select((v) => v.mediaPlaying));
    final n = ref.read(vehicleProvider.notifier);
    Widget key(String id, IconData icon, VoidCallback onTap, ControlStyle s) => GestureDetector(
          key: ValueKey('np-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            uiTap('np-$id');
            onTap();
          },
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: s.fill ?? p.slate, borderRadius: BorderRadius.circular(s.radius)),
            child: Icon(icon, size: size * 0.45, color: s.foreground ?? p.bone),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        key('prev', Icons.skip_previous_rounded, n.mediaPrev, style),
        const SizedBox(width: 8),
        key('play', playing ? Icons.pause_rounded : Icons.play_arrow_rounded, playing ? n.mediaPause : n.mediaPlay, primary),
        const SizedBox(width: 8),
        key('next', Icons.skip_next_rounded, n.mediaNext, style),
      ],
    );
  }
}

class _NavClose extends ConsumerWidget {
  const _NavClose({required this.size, required this.style});
  final Size size;
  final ControlStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(uiThemeProvider);
    return GestureDetector(
      key: const ValueKey('nav-close'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        uiTap('nav-close');
        ref.read(vehicleProvider.notifier).dismissNav();
      },
      child: SizedBox.fromSize(size: size, child: Icon(Icons.close_rounded, size: 28, color: style.foreground ?? p.ash)),
    );
  }
}

/// Opens Apps, as the status strip's key does, or goes back to a projection
/// app as Classic's chip does (only an app for the ride on the move).
class _AppsKey extends ConsumerWidget {
  const _AppsKey({required this.size, required this.style});
  final Size size;
  final ControlStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(uiThemeProvider);
    final resume = ref.watch(projectionResumeProvider);
    final riding = ref.watch(ridingLockoutProvider);
    final back = resume != null && (resume.usableWhileRiding || !riding);
    final locked = ref.watch(vehicleProvider.select((v) => v.locked));
    // Apps waits for a stop, as the launcher itself does; the way back to an
    // app for the ride does not.
    final enabled = back || (!riding && !locked);
    return GestureDetector(
      key: const ValueKey('apps-key'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        uiTap('apps-key', {'resume': back, 'allowed': enabled});
        if (back) {
          ref.read(appManagerProvider.notifier).resumeProjection();
        } else if (!enabled) {
          if (riding) ref.read(toastProvider.notifier).show('Apps open when the scooter is stopped');
        } else {
          ref.read(appLauncherOpenProvider.notifier).open();
        }
      },
      child: _Dimmed(
        enabled: enabled,
        ground: _groundUnder(ref, style, p),
        builder: (dim) {
          final fg = dim(style.foreground ?? p.bone);
          return Container(
            width: size.width,
            height: size.height,
            decoration: BoxDecoration(
              color: dim(style.fill ?? p.inkLift),
              borderRadius: BorderRadius.circular(style.radius),
              border: style.border == null ? null : Border.all(color: dim(style.border!), width: 2),
            ),
            alignment: Alignment.center,
            child: back
                ? Text(resume.chipName.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: style.fontFamily ?? DashText.family, fontSize: style.labelSize, fontWeight: FontWeight.w600, color: fg))
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    style.customGlyph != null ? style.customGlyph!(fg) : AppsIcon(size: 28, color: fg),
                    if (size.width >= 140) ...[
                      const SizedBox(width: 8),
                      Text('APPS', style: TextStyle(fontFamily: style.fontFamily ?? DashText.family, fontSize: style.labelSize, fontWeight: FontWeight.w600, letterSpacing: 2, color: fg)),
                    ],
                  ]),
          );
        },
      ),
    );
  }
}

class _ClassicParts implements ClassicParts {
  const _ClassicParts();

  // Each gauge sits in its own layer, so a speed tick repaints the dial
  // and nothing else on the head unit's GPU.
  @override
  Widget speedDial() => RepaintBoundary(
        child: Consumer(
          builder: (context, ref, _) => SpeedDial(
            speed: ref.watch(vehicleProvider.select((v) => v.speed)),
            accent: ref.watch(accentProvider),
            theme: ref.watch(uiThemeProvider),
            useMiles: ref.watch(useMilesProvider),
            stale: ref.watch(vehicleProvider.select((v) => v.hhmisStale)),
            mark: ref.watch(vehicleProvider.select(dialMarkFor)),
            cruiseSet: ref.watch(
              vehicleProvider.select((v) => v.cruiseMode == CruiseMode.active ? v.cruiseSetSpeed : null),
            ),
          ),
        ),
      );

  @override
  Widget powerBar() => RepaintBoundary(
        child: Center(
          child: Consumer(
            builder: (context, ref, _) => PowerBar(
              power: ref.watch(vehicleProvider.select((v) => v.power)),
              limited: ref.watch(powerViewProvider.select((p) => p.limited)),
              maxPower: ref.watch(vehicleProvider.select(powerBarMaxFor)),
              maxRegen: ref.watch(vehicleProvider.select(regenBarMaxFor)),
              accent: ref.watch(accentProvider),
              theme: ref.watch(uiThemeProvider),
            ),
          ),
        ),
      );

  @override
  Widget stateWordmark() => const RepaintBoundary(child: StateWordmark());

  // The ladder only matters once the motor is live; a parked scooter
  // shows the trunk button and nothing else in the left column.
  @override
  Widget modeLadder() => Consumer(
        builder: (context, ref, _) {
          final hasCustomMode = ref.watch(
            vehicleProvider.select((v) => v.customRide.enabled == true || v.customRideActive),
          );
          final rowHeight = ModeLadder.rowHeightFor(
            ModeLadder.rows.length + (hasCustomMode ? 1 : 0),
            ref.watch(alertBannerShiftProvider) + ref.watch(callBarShiftProvider),
          );
          // Not in reverse: the scooter is in none of these modes then,
          // and stock's single mode label reads REVERSE.
          final motorOn = ref.watch(vehicleProvider.select((v) => v.vehicleState.motorOn && !v.reverse));
          return AnimatedSwitcher(
            duration: DashMotion.normal,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(begin: const Offset(-0.15, 0), end: Offset.zero).animate(anim),
                child: child,
              ),
            ),
            child: motorOn
                ? RepaintBoundary(key: const ValueKey('mode-ladder'), child: ModeLadder(rowHeight: rowHeight))
                : const SizedBox.shrink(key: ValueKey('mode-ladder-off')),
          );
        },
      );

  @override
  Widget trunk() => const RepaintBoundary(child: DashboardTrunkButton());

  @override
  Widget resumeProjection() => Consumer(
        builder: (context, ref, _) {
          final resume = ref.watch(projectionResumeProvider);
          // Only an app for the ride (phone projection, Maps) may open
          // on the move: the way back to anything else waits, out of
          // sight, for the next stop.
          // What's new's way back takes this slot while it is up (Classic's
          // `noticeAt`); the app stays in Apps.
          final hidden = resume == null ||
              (!resume.usableWhileRiding && ref.watch(ridingLockoutProvider)) ||
              (ref.watch(whatsNewReturnProvider) != null && ref.watch(whatsNewReturnAtProvider) != null);
          return hidden ? const SizedBox.shrink() : RepaintBoundary(child: ResumeProjectionChip(name: resume.chipName));
        },
      );

  @override
  Widget leftKeys({double gap = 12}) => Consumer(
        builder: (context, ref, _) {
          final shortcut = ref.watch(shortcutAppProvider) != null;
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (shortcut) ...[shortcutKey(), SizedBox(width: gap)],
              trunk(),
            ],
          );
        },
      );

  @override
  Widget shortcutKey() => Consumer(
        builder: (context, ref, _) {
          final app = ref.watch(shortcutAppProvider);
          return app == null
              ? const SizedBox.shrink()
              : RepaintBoundary(child: _ShortcutKey(app: app, size: classicShortcutSize, classic: true));
        },
      );

  @override
  Widget widgetPages() => const RepaintBoundary(child: WidgetPanel());

  @override
  Widget tripStrip() => const RepaintBoundary(child: TripStrip());
}

/// Core's background layer, from the theme's description.
class BackgroundLayer extends StatelessWidget {
  const BackgroundLayer(this.spec, {super.key});
  final BackgroundSpec spec;

  @override
  Widget build(BuildContext context) => switch (spec) {
        SolidBackground(:final color) => ColoredBox(color: color),
        GradientBackground(:final colors, :final stops, :final begin, :final end) => DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(colors: colors, stops: stops, begin: begin, end: end)),
          ),
        AssetBackground(:final asset, :final wash) => Image.asset(
            asset,
            fit: BoxFit.fill,
            color: wash,
            colorBlendMode: BlendMode.srcOver,
            excludeFromSemantics: true,
          ),
        ImageBackground() => throw UnimplementedError('image backgrounds are not built'),
      };
}


// ---------------------------------------------------------------- entrance

/// When the cluster makes its entrance: once the dashboard first shows
/// unlocked and standing still, and at every unlock standing still. Never
/// on a way back from Settings or Apps, never on the move. The state counts
/// entrances due; [claim] marks one played, so a cluster built again plays
/// nothing.
class ClusterEntrance extends Notifier<int> {
  int _played = 0;

  @override
  int build() {
    ref.listen(vehicleProvider.select((v) => v.locked), (was, locked) {
      if (was == true && !locked && ref.read(vehicleProvider).provenStopped) state++;
    });
    final v = ref.read(vehicleProvider);
    return !v.locked && v.provenStopped ? 1 : 0;
  }

  bool claim() {
    if (state <= _played) return false;
    _played = state;
    return true;
  }
}

final clusterEntranceProvider = NotifierProvider<ClusterEntrance, int>(ClusterEntrance.new);

/// How long an entrance runs: a glance, over before a rider is ready to go.
const clusterEntranceLength = Duration(milliseconds: 1200);

/// Runs the entrance the cluster under it reads through [ClusterKit.entrance]:
/// 0 to 1 over [clusterEntranceLength], 1 the rest of the time. Cut to the
/// end the moment the scooter is not proven stopped.
class EntranceHost extends ConsumerStatefulWidget {
  const EntranceHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<EntranceHost> createState() => _EntranceHostState();
}

class _EntranceHostState extends ConsumerState<EntranceHost> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: clusterEntranceLength, value: 1);

  void _maybePlay() {
    if (!mounted) return;
    final n = ref.read(clusterEntranceProvider.notifier);
    if (!n.claim()) return;
    if (!ref.read(vehicleProvider).provenStopped) return;
    _c.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybePlay());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(clusterEntranceProvider, (_, _) => _maybePlay());
    ref.listen(vehicleProvider.select((v) => v.provenStopped), (_, stopped) {
      if (!stopped && _c.isAnimating) _c.value = 1;
    });
    return _EntranceScope(animation: _c, child: widget.child);
  }
}

class _EntranceScope extends InheritedWidget {
  const _EntranceScope({required this.animation, required super.child});
  final Animation<double> animation;

  @override
  bool updateShouldNotify(_EntranceScope old) => old.animation != animation;
}

class _Entrance extends StatelessWidget {
  const _Entrance(this.builder);
  final Widget Function(BuildContext, double) builder;

  @override
  Widget build(BuildContext context) {
    final a = context.dependOnInheritedWidgetOfExactType<_EntranceScope>()?.animation;
    if (a == null) return builder(context, 1);
    return AnimatedBuilder(animation: a, builder: (context, _) => builder(context, a.value));
  }
}
