import 'screen_state.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:material_ui/material_ui.dart' show TimeOfDay;

import '../providers/mock_provider.dart';
import '../services/analytics_logger.dart';
import '../services/prefs_service.dart';
import '../theme/colors.dart';
import '../theme/dash_theme.dart';
import 'settings_state.dart';
import 'theme_choice.dart';
import 'active_theme.dart';
import 'toast_state.dart';
import '../services/trusted_clock.dart';

/// Accent presets that read well on every built-in background.
const accentPresets = [
  Color(0xFF35D39E),
  Color(0xFF4CE0D2),
  Color(0xFF78AEFF),
  Color(0xFF6B5CE7),
  Color(0xFFD65CFF),
  Color(0xFFFF7A1A),
  Color(0xFFFF3B4E),
  Color(0xFFFFC53D),
];

/// The chosen theme, including any custom accents. Widgets should watch
/// [uiThemeProvider] instead, which eases between values.
final themeProvider = NotifierProvider<ThemeNotifier, DashTheme>(ThemeNotifier.new);

class ThemeNotifier extends Notifier<DashTheme> {
  @override
  DashTheme build() => themeFromPrefs();

  /// The palette on screen, from the stored choice (migrated from the keys
  /// before themes on the first start), with any saved accents over it.
  static DashTheme themeFromPrefs() {
    final choice = ThemeChoice.load();
    if (PrefsService.getString(PrefsKeys.themeChoice, '').isEmpty) choice.save();
    return choice.shownPalette;
  }

  /// The palette of a theme just kept, already stored by the caller.
  void show(DashTheme palette) => state = palette;

  /// Switching palettes drops any custom accents.
  void setTheme(DashTheme theme) {
    logSettingsChange('theme', state.name, theme.name);
    state = theme;
    final choice = ThemeChoice.load();
    choice.copyWith(palette: choice.idOf(theme), accents: const {}).save();
    ref.read(toastProvider.notifier).show('Style: ${theme.name}');
  }

  void setAccent(String mode, Color color) {
    logSettingsChange('theme.accent.$mode', null, color.toARGB32().toRadixString(16));
    state = state.withAccent(mode, color);
    _saveAccents();
    ref.read(toastProvider.notifier).show('$mode accent updated');
  }

  /// Only the accents that differ from the palette are stored.
  void _saveAccents() {
    final choice = ThemeChoice.load();
    final base = choice.paletteFor(choice.idOf(state)) ?? DashTheme.dark;
    choice.copyWith(accents: {
      for (final mode in DashTheme.accentModes)
        if (state.accentNamed(mode) != base.accentNamed(mode)) mode: state.accentNamed(mode).toARGB32(),
    }).save();
  }

  /// True when the active theme is the untouched built-in.
  bool isBase(DashTheme builtIn) => state == builtIn;
}

/// The palette on screen. A scooter on the charger sits for hours, often
/// at night in a garage: the charging screen is never a white panel, so a
/// rider on a light theme gets the dark palette while it is up.
final shownThemeProvider = Provider<DashTheme>((ref) {
  // Always a palette of the theme on screen: one theme's palette never
  // dresses another's cluster (a theme that failed hands Classic back its
  // default).
  final skin = ref.watch(activeSkinProvider);
  var chosen = ref.watch(themeProvider);
  // A theme on trial by day shows its day palette.
  if (!skin.palettes.any((p) => p.palette.name == chosen.name)) {
    chosen = ((chosen.isLight ? skin.defaultDay : null) ?? skin.defaultNight).palette;
  }
  if (!chosen.isLight || skin.keepPaletteOnCharging) return chosen;
  final charging = ref.watch(screenStateProvider.select((s) => s == ScreenState.charging));
  return charging ? ref.watch(dayNightStylesProvider.select((s) => s.night)) : chosen;
});

final uiThemeProvider = NotifierProvider<UiThemeNotifier, DashTheme>(UiThemeNotifier.new);

/// Eases every colour toward [themeProvider] over 500ms on a 16ms timer,
/// so painters that cannot animate a whole palette still transition.
class UiThemeNotifier extends Notifier<DashTheme> {
  static const duration = Duration(milliseconds: 500);
  static const step = Duration(milliseconds: 16);
  Timer? _timer;

  @override
  DashTheme build() {
    ref.onDispose(() => _timer?.cancel());
    ref.listen(shownThemeProvider, (_, target) => _animateTo(target));
    final initial = ref.read(shownThemeProvider);
    DashColors.current = initial;
    return initial;
  }

  void _animateTo(DashTheme target) {
    _timer?.cancel();
    // Static token readers snap to the target when the tree rebuilds; only
    // widgets watching this provider ease between palettes.
    DashColors.current = target;
    final from = state;
    var ticks = 0;
    // Counting ticks rather than reading the wall clock keeps the easing
    // deterministic under fake timers in tests.
    _timer = Timer.periodic(step, (t) {
      ticks++;
      final x = (ticks * step.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
      final eased = 1 - (1 - x) * (1 - x);
      state = x >= 1 ? target : DashTheme.lerp(from, target, eased);
      if (x >= 1) {
        t.cancel();
        _timer = null;
      }
    });
  }
}

/// The style the dash wears by day (a light one) and by night (a dark
/// one). Auto theme switches between the two; the rider picks either at
/// any time, and one picked for the other half of the day waits for its
/// turn. A style put on screen any other way (by hand with auto theme
/// off, or from the dev panel) becomes its side's choice, as before.
final dayNightStylesProvider =
    NotifierProvider<DayNightStyles, ({DashTheme day, DashTheme night})>(DayNightStyles.new);

class DayNightStyles extends Notifier<({DashTheme day, DashTheme night})> {
  @override
  ({DashTheme day, DashTheme night}) build() {
    final current = ref.read(themeProvider);
    final choice = ThemeChoice.load();
    var night = choice.paletteFor(choice.night) ?? choice.skin.defaultNight.palette;
    // A theme with no light palette has no day: it stays as it is.
    var day = choice.paletteFor(choice.day) ?? choice.skin.defaultDay?.palette ?? night;
    if (current.isLight) {
      day = current;
    } else {
      night = current;
    }
    _store(day: day, night: night);
    ref.listen(themeProvider, (_, t) => _remember(t));
    return (day: day, night: night);
  }

  static void _store({DashTheme? day, DashTheme? night}) {
    final choice = ThemeChoice.load();
    choice.copyWith(day: day == null ? null : choice.idOf(day), night: night == null ? null : choice.idOf(night)).save();
  }

  void _remember(DashTheme t) {
    if (t.isLight) {
      _store(day: t);
      state = (day: t, night: state.night);
    } else {
      _store(night: t);
      state = (day: state.day, night: t);
    }
  }

  /// The day style. On screen at once if it is day on the dash now;
  /// otherwise kept for the next switch to day.
  void setDay(DashTheme t) => _set(t, light: true);

  void setNight(DashTheme t) => _set(t, light: false);

  void _set(DashTheme t, {required bool light}) {
    if (t.isLight != light) return;
    if (ref.read(themeProvider).isLight == light) {
      ref.read(themeProvider.notifier).setTheme(t);
      return;
    }
    logSettingsChange(light ? 'theme.day' : 'theme.night', (light ? state.day : state.night).name, t.name);
    _remember(t);
    ref.read(toastProvider.notifier).show('${light ? 'Day' : 'Night'} style: ${t.name}');
  }
}

final autoThemeProvider = NotifierProvider<AutoThemeScheduler, bool>(AutoThemeScheduler.new);

/// Switches to the rider's day style during the auto dark mode's light
/// hours (or when the ambient sensor reads bright) and to their night style
/// otherwise ([dayNightStylesProvider]).
/// Re-evaluates on every vehicle clock tick, on every ambient reading and
/// whenever the schedule changes, but switches the theme only when its
/// decision changes: a theme the rider picks holds until the next sunrise
/// or sunset, as automatic appearance does on phones. A change to the auto
/// setting itself applies at once. State is "currently light".
class AutoThemeScheduler extends Notifier<bool> {
  bool? _decided;

  /// When the saved decision was made, until the first evaluation after a
  /// start has checked it: a sunrise or sunset that passed while the
  /// scooter was off makes it stale.
  DateTime? _decidedAt;

  /// Test hook so time-based evaluation doesn't depend on the
  /// wall clock. Pin a specific moment and the suite stays deterministic.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  bool build() {
    // Built now, so a style the rider puts on screen before the first
    // switch is already remembered as its side's.
    ref.read(dayNightStylesProvider);
    final saved = PrefsService.getString(PrefsKeys.autoThemeDecision, '').split('|');
    final savedAt = saved.length == 2 ? int.tryParse(saved[1]) : null;
    if (savedAt != null && (saved[0] == 'light' || saved[0] == 'dark')) {
      _decided = saved[0] == 'light';
      _decidedAt = DateTime.fromMillisecondsSinceEpoch(savedAt);
    }
    ref.listen(autoDarkModeProvider, (_, _) => _evaluate(force: true));
    ref.listen(vehicleProvider.select((v) => v.time), (_, _) => _evaluate());
    ref.listen(vehicleProvider.select((v) => v.ambientReading), (_, _) => _evaluate());
    // Once at start: otherwise a boot at night shows Light until the
    // minute turns over.
    Future.microtask(() {
      if (ref.mounted) _evaluate();
    });
    return false;
  }

  static bool isLightHours(TimeOfDay now, AutoDarkMode mode) {
    final n = now.hour * 60 + now.minute;
    final light = mode.lightAfter.hour * 60 + mode.lightAfter.minute;
    final dark = mode.darkAfter.hour * 60 + mode.darkAfter.minute;
    return light <= dark ? (n >= light && n < dark) : (n >= light || n < dark);
  }

  void _evaluate({bool force = false}) {
    if (force) _decided = null;
    final mode = ref.read(autoDarkModeProvider);
    if (mode.mode == AutoThemeMode.off) return;
    // The sensor mode goes by the light reading only on a scooter whose
    // sensor has proven itself (`VehicleData.ambientReading`). On a Gen 1
    // on 4.6.14 the value is the screen brightness echoed back: it once
    // fell 60 to 34 with the dusk dimming, never crossed the
    // dark threshold, and the dash was still Light 20 minutes after
    // sunset. Without a reading the schedule decides.
    final light = mode.mode == AutoThemeMode.ambientSensor ? ref.read(vehicleProvider).ambientReading : null;
    if (light != null) {
      evaluateAmbient(light);
      return;
    }
    // A clock that cannot be right (cold boot, no network: 19:17 on a
    // 2024 date in the middle of the afternoon) decides nothing; the theme stays
    // as it was. The clock string changes when the time arrives, which
    // brings the evaluation back here.
    if (!TrustedClock.trusted) return;
    final t = clock();
    final since = _decidedAt;
    if (since != null) {
      _decidedAt = null;
      if (switchedBetween(since, t, mode)) _decided = null;
    }
    _apply(isLightHours(TimeOfDay(hour: t.hour, minute: t.minute), mode));
  }

  /// Whether a light or dark switch time of [mode] falls after [from] and
  /// no later than [to].
  static bool switchedBetween(DateTime from, DateTime to, AutoDarkMode mode) {
    if (!to.isAfter(from)) return false;
    if (to.difference(from) >= const Duration(days: 1)) return true;
    for (final b in [mode.lightAfter, mode.darkAfter]) {
      var at = DateTime(from.year, from.month, from.day, b.hour, b.minute);
      if (!at.isAfter(from)) at = at.add(const Duration(days: 1));
      if (!at.isAfter(to)) return true;
    }
    return false;
  }

  /// Time-based pass. Public for tests and the dev panel.
  void evaluate(TimeOfDay now) {
    final mode = ref.read(autoDarkModeProvider);
    if (mode.mode != AutoThemeMode.timeBased) return;
    _apply(isLightHours(now, mode));
  }

  /// Ambient pass with hysteresis: bright above the light threshold, dark
  /// below the dark threshold, unchanged in between.
  void evaluateAmbient(int ambient) {
    final mode = ref.read(autoDarkModeProvider);
    if (mode.mode != AutoThemeMode.ambientSensor || ref.read(vehicleProvider).ambientReading == null) return;
    final String decision;
    if (ambient > mode.ambientLightThreshold) {
      decision = 'light';
      _apply(true);
    } else if (ambient < mode.ambientDarkThreshold) {
      decision = 'dark';
      _apply(false);
    } else {
      decision = 'hysteresis';
    }
    // Diagnostic: the ambient sensor on this hardware was observed reporting
    // 100 in dim indoor conditions. Log the value + thresholds
    // + decision so we can verify what's actually triggering theme flips.
    logEvent('safety', 'auto_theme_eval', {
      'ambient': ambient,
      'light_threshold': mode.ambientLightThreshold,
      'dark_threshold': mode.ambientDarkThreshold,
      'decision': decision,
    });
  }

  void _apply(bool light) {
    state = light;
    if (_decided == light) return;
    _decided = light;
    PrefsService.setString(PrefsKeys.autoThemeDecision, '${light ? 'light' : 'dark'}|${clock().millisecondsSinceEpoch}');
    final current = ref.read(themeProvider);
    final styles = ref.read(dayNightStylesProvider);
    // A theme without a light palette does not switch by time of day.
    if (styles.day == styles.night) return;
    if (light && !current.isLight) {
      ref.read(themeProvider.notifier).setTheme(styles.day);
    } else if (!light && current.isLight) {
      ref.read(themeProvider.notifier).setTheme(styles.night);
    }
  }
}

/// Ambient 0 (dark) reads at 30 so the cluster stays legible; 100 (sun)
/// is full brightness.
int autoScreenBrightness(int ambient) => (ambient * 0.7 + 30).round().clamp(30, 100);

/// Quick-adjust presets for the control panel's brightness button.
const brightnessPresets = [30, 60, 100];

/// Low / Medium / High for the presets; anything else shows as a percent.
String brightnessLabel(int level) => switch (level) {
      30 => 'Low',
      60 => 'Medium',
      100 => 'High',
      _ => '$level%',
    };

int nextBrightnessPreset(int current) {
  for (final p in brightnessPresets) {
    if (p > current) return p;
  }
  return brightnessPresets.first;
}
