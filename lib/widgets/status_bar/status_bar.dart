import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/battery_health.dart';
import '../../models/vehicle_data.dart';
import '../../providers/mock_provider.dart';
import '../../state/battery_health_state.dart';
import '../../state/riding_settings.dart';
import '../../state/control_panel.dart';
import '../../state/crash_recovery.dart';
import '../../state/error_state.dart';
import '../../state/media_state.dart';
import '../../state/firmware_state.dart';
import '../../state/ota_state.dart';
import '../../state/riding_lockout.dart';
import '../../state/apps_state.dart';
import '../../state/hotspot_state.dart';
import '../../state/settings_state.dart';
import '../../state/theme_state.dart';
import '../../state/active_theme.dart';
import '../../themes/engine/core_kit.dart' show CoreKit;
import '../../themes/engine/theme_api.dart'
    show StatusLampAssets, TelltaleAnchor;
import '../indicators/telltale_strip.dart';
import '../../screens/diagnostics/diagnostics_screen.dart';
import '../../state/toast_state.dart';
import '../../theme/colors.dart';
import '../../theme/signal_colors.dart';
import '../../theme/dash_theme.dart';
import '../../theme/typography.dart';
import '../indicators/beam_icon.dart';
import '../indicators/telltale_icons.dart';
import '../indicators/turn_arrow.dart';
import '../../theme/tokens.dart';
import 'status_icons.dart';
import '../debug/bookmark_gesture.dart';
import '../../services/analytics_logger.dart';

/// 72px strip across the top of every screen. Tell-tales on the left, clock
/// in the centre, connectivity on the right.
class StatusBar extends ConsumerWidget {
  const StatusBar({
    super.key,
    this.arrows = true,
    this.headlamps = true,
    this.dashboardFooter = false,
  });

  static const height = 72.0;
  static const controlHeight = DashTouch.min;
  static const centeredFooterHeight = controlHeight + height;

  /// False when the strip lies along the bottom: the turn signals stay in
  /// the top corners ([TurnCorners]).
  final bool arrows;
  final bool headlamps;
  final bool dashboardFooter;

  // Apps and Settings sit with the connectivity icons, clear of the clock:
  // the left of the strip is the scooter's own tell-tales, which come and go.
  static const _systemCell = 72.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = ref.watch(activeSkinProvider);
    final anchor = skin.host.telltales;
    final clockOnRight = dashboardFooter && skin.host.statusClockOnRight;
    final footerSignals = dashboardFooter && skin.host.footerSignals;
    final rightShift = dashboardFooter ? skin.host.statusRightShift : 0.0;
    final hasCenter = dashboardFooter && skin.host.hasStatusCenter;
    final telltalesHere = anchor == TelltaleAnchor.inStatus;
    final highBeam = ref.watch(vehicleProvider.select((v) => v.highBeam));
    final lowBeam = ref.watch(vehicleProvider.select((v) => v.lowBeam));
    final beamAuto = ref.watch(
      vehicleProvider.select(
        (v) =>
            v.smartHeadlight == SmartHeadlight.auto &&
            (v.highBeam || v.lowBeam),
      ),
    );
    final positionLight = ref.watch(
      vehicleProvider.select((v) => v.positionLight),
    );
    final sideStand = ref.watch(vehicleProvider.select((v) => v.sideStand));
    final derated = ref.watch(vehicleProvider.select((v) => v.deratingActive));
    final trunkOpen = ref.watch(
      vehicleProvider.select((v) => v.trunkOpen && v.trunkStateKnown),
    );
    final time = ref.watch(vehicleProvider.select((v) => v.time));
    final bars = ref.watch(vehicleProvider.select((v) => v.shownSignalBars));
    final wifi = ref.watch(vehicleProvider.select((v) => v.wifiConnected));
    final hotspot = ref.watch(vehicleProvider.select((v) => v.hotspotOn));
    final bt = ref.watch(vehicleProvider.select((v) => v.btConnected));
    final btDot = ref.watch(
      vehicleProvider.select(
        (v) => !v.btConnected
            ? null
            : v.callActive
            ? DashColors.normal
            : v.mediaPlaying
            ? DashColors.eco
            : null,
      ),
    );
    final riding = ref.watch(ridingLockoutProvider);
    final locked = ref.watch(vehicleProvider.select((v) => v.locked));
    // Settings, apps, Bluetooth and the OTA bell need the scooter unlocked
    // and stopped; the rest of the strip is read-only.
    final interactive = !riding && !locked;
    final errorMinimized = ref.watch(errorMinimizedProvider);
    final badge = ref.watch(bellProvider);
    final theme = ref.watch(uiThemeProvider);
    final kit = CoreKit(theme);
    final leading = dashboardFooter ? skin.buildStatusLeading(kit) : null;
    final center = hasCenter ? skin.buildStatusCenter(kit) : null;
    // The pack's own limits, as the pages read them: past the pre-derate
    // point in warning, past the scooter's error point in critical.
    final packHeat = ref.watch(
      vehicleProvider.select(
        (v) => v.batteryTemp > v.thermalLimits.cellError
            ? theme.critical
            : v.batteryTemp >
                  v.thermalLimits.cellWarn - VehicleData.thermalAdvance
            ? theme.warning
            : null,
      ),
    );
    final serviceDue = ref.watch(
      vehicleProvider.select(
        (v) => v.serviceIndicator && VehicleData.serviceIndicatorVerified,
      ),
    );
    final gps = ref.watch(vehicleProvider.select((v) => v.gpsFix));
    final cellWarning = ref.watch(cellWarningProvider);
    final trueRangeOn = ref.watch(
      ridingSettingsProvider.select(
        (s) => s.isOn(RidingFeature.predictedRange),
      ),
    );
    final leftSwitchFailed = ref.watch(leftSwitchFailureProvider);

    final actionsAbove = hasCenter && ref.watch(_statusActionsAboveProvider);
    final actions = [
      if (interactive) ...[
        _Cell(
          id: 'status-apps',
          width: _systemCell,
          onTap: () {
            uiTap('status-apps');
            ref.read(appLauncherOpenProvider.notifier).open();
          },
          child: AppsIcon(size: 24),
        ),
        _Cell(
          id: 'status-settings',
          width: _systemCell,
          onTap: () {
            uiTap('status-settings');
            ref.read(settingsScreenOpenProvider.notifier).open();
          },
          child: GearIcon(color: DashColors.ash, size: 24),
        ),
      ],
    ];

    final warnings = [
      if (packHeat != null) ...[
        const SizedBox(width: 18),
        SizedBox(
          key: const ValueKey('status-temp'),
          width: 24,
          child: Center(child: ThermometerIcon(color: packHeat)),
        ),
      ],
      if (serviceDue) ...[
        const SizedBox(width: 18),
        SizedBox(
          key: const ValueKey('status-service'),
          width: 24,
          child: Center(child: WrenchIcon(color: theme.warning)),
        ),
      ],
      if (trueRangeOn &&
          cellWarning != null &&
          cellWarning.severity != CellWarningSeverity.advisory) ...[
        const SizedBox(width: 18),
        _CellWarningButton(warning: cellWarning, theme: theme),
      ],
      // Keep reduced power visible until the scooter clears it.
      if (derated) ...[
        const SizedBox(width: 22),
        KeyedSubtree(
          key: const ValueKey('status-derated'),
          child: _Chip('reduced power', icon: Icons.speed_rounded),
        ),
      ],
      if (sideStand) ...[const SizedBox(width: 26), _Chip('side stand')],
      if (trunkOpen) ...[
        const SizedBox(width: 22),
        Padding(padding: EdgeInsets.only(top: 3), child: TrunkOpenIcon()),
      ],
      if (leftSwitchFailed) ...[
        const SizedBox(width: 22),
        _Chip('left switch', icon: Icons.bolt_rounded),
      ],
      if (anchor == TelltaleAnchor.statusLeft) ...[
        const SizedBox(width: 22),
        const RepaintBoundary(child: TelltaleStrip()),
      ],
      if (errorMinimized) ...[
        const SizedBox(width: 22),
        GestureDetector(
          key: const ValueKey('status-error'),
          behavior: HitTestBehavior.opaque,
          onTap: ref.read(errorMinimizedProvider.notifier).expand,
          child: _Chip(
            'Error — tap to view',
            icon: Icons.error_outline_rounded,
          ),
        ),
      ],
    ];

    return SizedBox(
      height: hasCenter ? centeredFooterHeight : height,
      child: Stack(
        children: [
          if (arrows)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: height,
              child: TurnCorners(
                compact: footerSignals,
                besideCenter: footerSignals && hasCenter,
              ),
            ),
          Positioned.fill(
            child: CustomMultiChildLayout(
              delegate: _StripLayout(
                clockGivesWay: !telltalesHere,
                rightShift: rightShift,
                besideCenter: footerSignals && hasCenter,
              ),
              children: [
                if (leading != null)
                  LayoutId(id: _Slot.leading, child: leading),
                if (actionsAbove)
                  LayoutId(
                    id: _Slot.actions,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: actions,
                    ),
                  ),
                if (hasCenter && warnings.isNotEmpty)
                  LayoutId(
                    id: _Slot.warnings,
                    child: SizedBox(
                      height: height,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: warnings,
                      ),
                    ),
                  ),
                if (center != null) LayoutId(id: _Slot.center, child: center),
                LayoutId(
                  id: _Slot.left,
                  child: SizedBox(
                    height: height,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (footerSignals)
                          _FooterStatusLamps(
                            assets: skin.host.footerLampAssets,
                          ),
                        if (headlamps && !footerSignals) ...[
                          BeamIcon(high: false, on: lowBeam && !highBeam),
                          const SizedBox(width: 18),
                          BeamIcon(high: true, on: highBeam),
                        ],
                        if (headlamps && !footerSignals && beamAuto) ...[
                          const SizedBox(width: 8),
                          Text(
                            'AUTO',
                            key: const ValueKey('status-beam-auto'),
                            style: DashText.caption(
                              18,
                              color: highBeam
                                  ? SignalColors.highBeam
                                  : SignalColors.lowBeam,
                            ).copyWith(letterSpacing: 0.8),
                          ),
                        ],
                        // Keep the DRL visible with either beam.
                        if (headlamps && !footerSignals && positionLight) ...[
                          const SizedBox(width: 18),
                          TelltaleIcon(
                            key: const ValueKey('status-position-light'),
                            glyph: TelltaleGlyph.positionLight,
                            color: SignalColors.lowBeam,
                            background: theme.ink,
                          ),
                        ],
                        if (!hasCenter) ...warnings,
                      ],
                    ),
                  ),
                ),
                if (!clockOnRight)
                  LayoutId(
                    id: _Slot.middle,
                    // A theme may put the tell-tales here instead (`TelltaleAnchor`).
                    child: telltalesHere
                        ? const SizedBox(
                            height: height,
                            child: Center(
                              widthFactor: 1,
                              child: RepaintBoundary(child: TelltaleStrip()),
                            ),
                          )
                        : _StripClock(time: time, color: theme.bone),
                  ),
                LayoutId(
                  id: _Slot.right,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: height),
                      if (!actionsAbove) ...actions,
                      SignalIcon(bars: bars, none: bars == 0),
                      // Tap for Wi-Fi or hold for Connectivity settings.
                      GestureDetector(
                        key: const ValueKey('status-wifi'),
                        behavior: HitTestBehavior.opaque,
                        onTap: interactive
                            ? () {
                                uiTap('status-wifi');
                                ref
                                    .read(appManagerProvider.notifier)
                                    .openWifiPanel('status_bar');
                              }
                            : null,
                        onLongPress: interactive
                            ? () {
                                uiLongPress('status-wifi');
                                ref
                                    .read(settingsScreenOpenProvider.notifier)
                                    .open();
                                if (ref.read(settingsScreenOpenProvider)) {
                                  ref
                                      .read(settingsSectionProvider.notifier)
                                      .set(SettingsSection.connectivity);
                                }
                              }
                            : null,
                        child: SizedBox(
                          width: DashTouch.control,
                          height: height,
                          child: Center(child: WifiIcon(on: wifi)),
                        ),
                      ),
                      // Tap to disable the hotspot or hold to open its settings.
                      if (hotspot)
                        GestureDetector(
                          key: const ValueKey('status-hotspot'),
                          behavior: HitTestBehavior.opaque,
                          onTap: interactive
                              ? () {
                                  uiTap('status-hotspot');
                                  ref
                                      .read(hotspotProvider.notifier)
                                      .toggle('status_bar');
                                }
                              : null,
                          onLongPress: interactive
                              ? () {
                                  uiLongPress('status-hotspot');
                                  ref.read(hotspotProvider.notifier).openPage();
                                }
                              : null,
                          child: SizedBox(
                            width: DashTouch.control,
                            height: height,
                            child: const Center(child: HotspotIcon(on: true)),
                          ),
                        ),
                      GestureDetector(
                        key: const ValueKey('status-bt'),
                        behavior: HitTestBehavior.opaque,
                        onTap: interactive
                            ? ref.read(btScreenOpenProvider.notifier).open
                            : null,
                        onLongPress: interactive
                            ? ref.read(btScreenOpenProvider.notifier).open
                            : null,
                        child: SizedBox(
                          width: DashTouch.control,
                          height: height,
                          child: Center(
                            child: BluetoothIcon(on: bt, dot: btDot),
                          ),
                        ),
                      ),
                      if (clockOnRight)
                        if (hasCenter && footerSignals)
                          Flexible(
                            child: _StripClock(time: time, color: theme.bone),
                          )
                        else
                          _StripClock(time: time, color: theme.bone)
                      else ...[
                        // Show GPS once the scooter reports location updates.
                        if (!useAidlVehicle || gps) GpsIcon(on: gps),
                        SizedBox(width: useAidlVehicle && !gps ? 3 : 4),
                        GestureDetector(
                          key: const ValueKey('status-bell'),
                          behavior: HitTestBehavior.opaque,
                          onTap: badge && interactive
                              ? ref.read(otaScreenOpenProvider.notifier).open
                              : null,
                          child: SizedBox(
                            width: DashTouch.control,
                            height: height,
                            child: Center(child: BellIcon(badge: badge)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final _statusActionsAboveProvider = Provider<bool>(
  (ref) =>
      ref.watch(vehicleProvider.select((v) => v.hotspotOn && !v.locked)) &&
      !ref.watch(ridingLockoutProvider),
);

enum _Slot { leading, left, middle, right, center, actions, warnings }

/// The strip's three groups: the lamps from the left (after the left turn
/// signal), connectivity to the right (before the right one), the clock or
/// the tell-tales in the middle. The clock keeps the middle while it can; a
/// row of lamps and tell-tales that reaches it moves it towards the right,
/// then makes it smaller (to the text floor), and past that it steps out
/// until they go: the tell-tales are what a rider must see (2026-12-01,
/// Apex's tell-tales moved beside the lamps).
class _StripLayout extends MultiChildLayoutDelegate {
  _StripLayout({
    required this.clockGivesWay,
    required this.rightShift,
    required this.besideCenter,
  });
  final bool clockGivesWay;
  final double rightShift;
  final bool besideCenter;

  static const leftAt = 128.0;
  // The right group ends where the right turn arrow's box begins
  // (TurnCorners: 40 from the edge, 56 wide).
  static const rightInset = 96.0;
  static const gap = 16.0;

  /// Between the clock and the right group. Smaller than [gap]: Apps sits
  /// 24 px inside its cell and the clock's text 8 px inside its own, so they
  /// are still 36 px apart, and with the hotspot on that is what keeps the
  /// clock in the middle (test/conformance/strip_clock_test.dart).
  static const rightGap = 4.0;

  @override
  void performLayout(Size size) {
    final rowTop = size.height - StatusBar.height;
    final hasLeading = hasChild(_Slot.leading);
    if (hasLeading) {
      layoutChild(
        _Slot.leading,
        BoxConstraints.tight(const Size(133, StatusBar.height)),
      );
      positionChild(_Slot.leading, Offset(83, rowTop));
    }
    final leftStart = hasLeading ? 232.0 : leftAt;
    final left = layoutChild(_Slot.left, BoxConstraints.loose(size));
    positionChild(_Slot.left, Offset(leftStart, rowTop));
    final rightEnd = size.width - rightInset + rightShift;
    final rightRoom = besideCenter ? rightEnd - 824 : size.width;
    final right = layoutChild(
      _Slot.right,
      BoxConstraints(maxWidth: rightRoom, maxHeight: StatusBar.height),
    );
    final rightStart = rightEnd - right.width;
    positionChild(_Slot.right, Offset(rightStart, size.height - right.height));
    if (hasChild(_Slot.warnings)) {
      layoutChild(_Slot.warnings, BoxConstraints.loose(size));
      positionChild(_Slot.warnings, Offset(leftStart, 0));
    }
    if (hasChild(_Slot.actions)) {
      final actions = layoutChild(_Slot.actions, BoxConstraints.loose(size));
      positionChild(_Slot.actions, Offset(rightEnd - actions.width, 0));
    }
    if (hasChild(_Slot.center)) {
      final control = layoutChild(
        _Slot.center,
        BoxConstraints.tight(const Size(196, StatusBar.controlHeight)),
      );
      positionChild(
        _Slot.center,
        Offset((size.width - control.width) / 2, size.height - control.height),
      );
    }
    if (!hasChild(_Slot.middle)) return;
    if (!clockGivesWay) {
      final m = layoutChild(_Slot.middle, BoxConstraints.loose(size));
      positionChild(
        _Slot.middle,
        Offset((size.width - m.width) / 2, (size.height - m.height) / 2),
      );
      return;
    }
    final from = leftStart + left.width + gap;
    final to = rightStart - rightGap;
    final room = to - from;
    final m = layoutChild(
      _Slot.middle,
      BoxConstraints(maxWidth: room < 0 ? 0 : room, maxHeight: size.height),
    );
    var x = (size.width - m.width) / 2;
    if (x < from) x = from;
    if (x + m.width > to) x = to - m.width;
    positionChild(_Slot.middle, Offset(x, (size.height - m.height) / 2));
  }

  @override
  bool shouldRelayout(_StripLayout old) =>
      old.clockGivesWay != clockGivesWay ||
      old.rightShift != rightShift ||
      old.besideCenter != besideCenter;
}

/// The time in the strip, made smaller when the room [_StripLayout] gives
/// it is short, and left out when even the text floor would not fit.
class _StripClock extends StatelessWidget {
  const _StripClock({required this.time, required this.color});
  final String time;
  final Color color;

  static const padding = 8.0;

  @override
  Widget build(BuildContext context) {
    final style = DashText.clock.copyWith(color: color);
    return LayoutBuilder(builder: (context, c) {
      final natural = (TextPainter(text: TextSpan(text: time, style: style), textDirection: TextDirection.ltr, textScaler: TextScaler.noScaling)..layout()).width + 2 * padding;
      if (c.maxWidth < natural * DashType.floor / style.fontSize!) return const SizedBox.shrink();
      return SizedBox(
        height: StatusBar.height,
        width: natural < c.maxWidth ? natural : c.maxWidth,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ClockGestures(
            key: const ValueKey('status-clock'),
            child: SizedBox(
              height: StatusBar.height,
              child: Center(
                widthFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: padding),
                  child: Text(time, style: style),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// The turn signals, in the top corners of a 72 px band: in the status
/// strip, or on their own at the top of the dashboard when the strip lies
/// along the bottom.
class TurnCorners extends ConsumerWidget {
  const TurnCorners({
    super.key,
    this.compact = false,
    this.besideCenter = false,
  });

  final bool compact;
  final bool besideCenter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turnLeft = ref.watch(vehicleProvider.select((v) => v.turnLeft));
    final turnRight = ref.watch(vehicleProvider.select((v) => v.turnRight));
    final hazard = ref.watch(vehicleProvider.select((v) => v.hazard));
    final known =
        !compact || ref.watch(vehicleProvider.select((v) => v.hhmisKnown));
    final size = compact && !besideCenter
        ? const Size(40, 28)
        : const Size(56, 40);

    Widget arrow({required bool left}) => SizedBox.fromSize(
      size: size,
      child: FittedBox(
        child: TurnArrow(
          key: ValueKey(left ? 'turn-left' : 'turn-right'),
          on: known && ((left ? turnLeft : turnRight) || hazard),
          left: left,
          hazard: known && hazard,
          dimWhenOff: !compact,
        ),
      ),
    );
    return Stack(
      children: [
        Positioned(
          left: besideCenter
              ? 462
              : compact
              ? 20
              : 40,
          top: (StatusBar.height - size.height) / 2,
          child: arrow(left: true),
        ),
        Positioned(
          right: besideCenter
              ? 464
              : compact
              ? 48
              : 40,
          top: (StatusBar.height - size.height) / 2,
          child: arrow(left: false),
        ),
      ],
    );
  }
}

/// "Weak cell", spelled out: as a 16 px battery glyph with a mark in it,
/// beside the bell, a rider could not tell what it was. It is
/// there while a cell is giving way under load and for a few seconds
/// after, not for a pack that merely rests uneven. A tap says which cell
/// and by how much, with the way to the battery page.
class _CellWarningButton extends ConsumerWidget {
  const _CellWarningButton({required this.warning, required this.theme});
  final CellWarning warning;
  final DashTheme theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = theme.warning;
    return GestureDetector(
      key: const ValueKey('status-cell-warning'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        uiTap('status-cell-warning', {'cell': warning.weakCellIndex});
        ref.read(toastProvider.notifier).show(warning.message, type: ToastType.warning, duration: const Duration(seconds: 6));
        // Parked, the battery page shows every cell; on the move the
        // message is all there is room and attention for.
        if (!ref.read(ridingLockoutProvider) && !ref.read(vehicleProvider).locked) {
          ref.read(diagTabProvider.notifier).set(DiagTab.battery);
          ref.read(diagnosticsOpenProvider.notifier).open();
        }
      },
      child: SizedBox(
        height: StatusBar.height,
        child: Center(
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(DashRadius.chip),
              border: Border.all(color: color, width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CellWarningIcon(color: color),
                const SizedBox(width: 6),
                Text('Weak cell', style: DashText.caption(18, color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, {this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: DashColors.warning, width: 1.5),
        borderRadius: BorderRadius.circular(DashRadius.chip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: DashColors.warning),
            const SizedBox(width: 4),
          ],
          Text(label, style: DashText.caption(18, color: DashColors.warning)),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.id, required this.width, required this.onTap, required this.child});
  final String id;
  final double width;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: ValueKey(id),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(width: width, height: StatusBar.height, child: Center(child: child)),
      );
}

/// Footer tell-tales keep their slots as telemetry changes.
class _FooterStatusLamps extends ConsumerWidget {
  const _FooterStatusLamps({this.assets});

  final StatusLampAssets? assets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (known, hill, high, low, drl, auto) = ref.watch(
      vehicleProvider.select(
        (v) => (
          v.hhmisKnown,
          v.hillHoldActive,
          v.highBeam,
          v.lowBeam,
          v.positionLight,
          v.smartHeadlight == SmartHeadlight.auto,
        ),
      ),
    );
    final palette = ref.watch(uiThemeProvider);

    Widget lamp(
      String id,
      String label,
      bool active,
      Widget glyph, {
      bool automatic = false,
      double scale = 1,
    }) => SizedBox(
      width: 42,
      child: active && known
          ? Semantics(
              key: ValueKey(id),
              label: automatic ? '$label active, automatic' : '$label active',
              child: Center(
                child: SizedBox(
                  width: 34 * scale,
                  height: 30 * scale,
                  child: FittedBox(child: glyph),
                ),
              ),
            )
          : null,
    );

    Widget artwork(String? asset, Color color, Widget fallback) => asset == null
        ? fallback
        : Image.asset(
            asset,
            width: 32,
            height: 32,
            color: color,
            excludeFromSemantics: true,
          );

    final green = SignalColors.lowBeamFor(light: palette.isLight);
    final blue = SignalColors.highBeamFor(light: palette.isLight);
    return Row(
      children: [
        lamp(
          'footer-hill-hold',
          'Hill hold',
          hill,
          TelltaleIcon(glyph: TelltaleGlyph.hillHold, color: palette.normal),
        ),
        lamp(
          'footer-high-beam',
          'High beam',
          high,
          artwork(assets?.highBeam, blue, const BeamIcon(high: true, on: true)),
          automatic: auto,
        ),
        lamp(
          'footer-low-beam',
          'Low beam',
          low && !high,
          artwork(
            assets?.lowBeam,
            green,
            const BeamIcon(high: false, on: true),
          ),
          automatic: auto,
        ),
        lamp(
          'footer-drl',
          'Daytime running lights',
          drl,
          artwork(
            assets?.drl,
            green,
            TelltaleIcon(glyph: TelltaleGlyph.positionLight, color: green),
          ),
          scale: assets?.drlScale ?? 1,
        ),
        if (known && auto && (low || high))
          Text(
            'AUTO',
            maxLines: 1,
            style: DashText.caption(18, color: high ? blue : green),
          ),
      ],
    );
  }
}
