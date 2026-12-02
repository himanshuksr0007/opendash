import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/mock_provider.dart';
import '../services/analytics_logger.dart';
import '../services/prefs_service.dart';
import '../themes/engine/theme_api.dart';
import '../themes/registry.dart';
import 'active_theme.dart';
import 'settings_state.dart';
import 'theme_choice.dart';
import 'theme_states.dart';
import 'theme_trial.dart';
import 'whats_new.dart';

/// A theme the rider may pick ([selectableThemesProvider]), has never been
/// offered (`PrefsKeys.themeSeen`) and does not use. One card, once, per
/// theme an update (or the catalogue, or joining beta) brings.
final themeOfferProvider = NotifierProvider<ThemeOffer, String?>(ThemeOffer.new);

class ThemeOffer extends Notifier<String?> {
  /// Once per start, before anything of this run is stored: every install
  /// knows only Classic, so a theme it has not been shown gets its card at
  /// the first calm stop. A fresh install once got none, on the idea that
  /// the themes are in Settings → Display; a fresh install then never met
  /// Apex (owner's install, 2026-11-30: setup, then nothing).
  ///
  /// An install that ran before on Classic is told once where its quick
  /// controls went ([ThemeMoved]); a fresh one ([firstStart]) never knew
  /// them anywhere else.
  static void decideSeen({bool firstStart = false}) {
    if (!PrefsService.has(PrefsKeys.themeSeen)) PrefsService.setString(PrefsKeys.themeSeen, classicTheme.id);
    if (!PrefsService.has(PrefsKeys.themeMoved)) {
      final kept = ThemeChoice.load().theme;
      PrefsService.setString(PrefsKeys.themeMoved, !firstStart && kept == classicTheme.id ? kept : '');
    }
  }

  var _batch = const <String>[];

  @override
  String? build() {
    _batch = _unseen();
    return _batch.isEmpty ? null : _batch.first;
  }

  /// Every theme on offer now, in the registry's order. More than one (an
  /// update that brought several) is one card and one answer: six cards at
  /// six stops would be five too many.
  List<String> get batch => state == null ? const [] : _batch;

  List<String> _unseen() {
    // Nothing decided (no stored prefs at all): nothing offered.
    if (!PrefsService.has(PrefsKeys.themeSeen)) return const [];
    final seen = PrefsService.getString(PrefsKeys.themeSeen, '').split(',').toSet();
    final kept = ref.watch(storedThemeIdProvider);
    return [
      for (final t in ref.watch(discoverableThemesProvider))
        if (t.id != kept && t.id != classicTheme.id && !seen.contains(t.id)) t.id,
    ];
  }

  void _answered(List<String> ids, String answer) {
    final seen = PrefsService.getString(PrefsKeys.themeSeen, '').split(',').where((s) => s.isNotEmpty).toSet()..addAll(ids);
    PrefsService.setString(PrefsKeys.themeSeen, seen.join(','));
    for (final id in ids) {
      logEvent('theme', 'offered', {'theme': id, 'answer': answer, if (ids.length > 1) 'with': ids.length});
    }
    state = null;
  }

  void tryIt({String source = 'card'}) {
    final id = state;
    if (id == null) return;
    _answered([id], 'try');
    ref.read(themeTrialProvider.notifier).start(id, source: source);
  }

  /// Several at once: answered together, and the rider is taken to the
  /// themes to look and try from there.
  void seeAll() {
    final ids = batch;
    if (ids.isEmpty) return;
    _answered(ids, 'see_all');
    openThemeList(ref);
  }

  /// Final for what is on offer; a dot on Settings → Display says where.
  void notNow() {
    final ids = batch;
    if (ids.isEmpty) return;
    _answered(ids, 'not_now');
    PrefsService.setBool(PrefsKeys.themeDot, true);
    ref.invalidate(themeDotProvider);
  }
}

/// What the card offers: one theme to try, or several to look at.
final themeOfferBatchProvider = Provider<List<String>>((ref) {
  ref.watch(themeOfferProvider);
  return ref.read(themeOfferProvider.notifier).batch;
});

/// The card may be up now: unlocked, proven stopped, nothing else asking
/// for the rider's attention. Moving off hides it until the next stop.
/// While an update's What's new is unread, that card is the offer.
final themeOfferShownProvider = Provider<String?>((ref) {
  final id = ref.watch(themeOfferProvider);
  if (id == null || ref.watch(whatsNewPendingProvider) != null) return null;
  // It used to come up over Settings and Apps too, with only the riding
  // and lock gates; the What's new card's home-only rule is the right one.
  return ref.watch(homeCalmProvider) ? id : null;
});

/// A dot on Settings → Display after "Not now", until the picker is opened.
final themeDotProvider = NotifierProvider<ThemeDot, bool>(ThemeDot.new);

class ThemeDot extends Notifier<bool> {
  @override
  bool build() => PrefsService.getBool(PrefsKeys.themeDot, false);

  void seen() {
    if (!state) return;
    PrefsService.setBool(PrefsKeys.themeDot, false);
    state = false;
  }
}

/// "Where things are on" a theme: once after Keep, again from Settings →
/// Display, and once after an update moved something on the rider's own
/// theme. Generated ([tourFor]) from the theme's host choices and its
/// [ThemeTour], so a new theme gets a correct tour without writing one.
class ThemeGuide {
  const ThemeGuide({required this.theme, required this.lines, this.moved = false});
  final String theme;
  final List<GuideLine> lines;

  /// Told after an update moved something on the rider's own theme
  /// ([ThemeMoved]), not after a Keep.
  final bool moved;

  /// One card, read at a stop.
  static const most = 6;
}

class GuideLine {
  const GuideLine(this.text, {this.moved = false});
  final String text;

  /// Somewhere else on the theme the rider knew before.
  final bool moved;

  @override
  bool operator ==(Object other) => other is GuideLine && other.text == text && other.moved == moved;
  @override
  int get hashCode => Object.hash(text, moved);
  @override
  String toString() => moved ? 'moved: $text' : text;
}

/// Where things are on [to], in a fixed order: the status bar where it is
/// not at the top, the quick controls, Apps, the swiped pages, the mode, the
/// shortcut key; then anything else that moved from [before]. Each entry
/// that moved from [before] is marked. Over [ThemeGuide.most], the last
/// entries that did not move are left out.
List<GuideLine> tourFor(DashSkin to, {HostChoices? before}) {
  final h = to.host;
  final moved = before == null ? const <HostChange>{} : h.changesFrom(before).toSet();
  GuideLine line(HostChange c) => GuideLine(hintFor(c, h), moved: moved.contains(c));
  final tour = to.tour;
  final lines = [
    if (h.statusStrip == StripEdge.bottom || moved.contains(HostChange.statusStrip)) line(HostChange.statusStrip),
    line(HostChange.quickControls),
    line(HostChange.appsEntry),
    if (tour?.panel case final p?) GuideLine('Swipe ${p.place}: ${p.names.join(', ')}'),
    if (tour != null) GuideLine('Mode: on ${tour.mode}; change it on the handlebar'),
    if (tour?.shortcutKey ?? false) const GuideLine('Shortcut key: choose it in Settings → Display'),
    if (moved.contains(HostChange.nav)) line(HostChange.nav),
  ];
  while (lines.length > ThemeGuide.most) {
    lines.removeAt(lines.lastIndexWhere((l) => !l.moved));
  }
  return lines;
}

final themeGuideProvider = NotifierProvider<ThemeGuideNotifier, ThemeGuide?>(ThemeGuideNotifier.new);

class ThemeGuideNotifier extends Notifier<ThemeGuide?> {
  @override
  ThemeGuide? build() {
    ref.listen(vehicleProvider.select((v) => v.locked || !v.provenStopped), (_, away) {
      if (away) state = null;
    });
    return null;
  }

  /// After a Keep from [from] to [to]: the tour, what moved marked; only the
  /// first time [to] is kept, or when its tour changed since it was last
  /// shown (a rider switching back and forth is not toured each time).
  void afterKeep(String from, String to) {
    final tour = tourFor(themeById(to)).map((l) => l.text).join('\n');
    final guided = _guided();
    if (guided[to] == tour) return;
    PrefsService.setString(PrefsKeys.themeGuided, jsonEncode({...guided, to: tour}));
    logEvent('theme', 'guide', {'theme': to, 'changes': [for (final c in hostChanges(from, to)) c.name], 'replay': false});
    state = ThemeGuide(theme: to, lines: tourFor(themeById(to), before: themeById(from).host));
  }

  static Map<String, String> _guided() {
    try {
      final m = jsonDecode(PrefsService.getString(PrefsKeys.themeGuided, '{}'));
      return {if (m is Map) for (final e in m.entries) if (e.value is String) '${e.key}': e.value as String};
    } on FormatException {
      return {};
    }
  }

  /// From Settings → Display: the tour of the rider's theme, nothing marked.
  void replay() {
    final to = ref.read(storedThemeIdProvider);
    logEvent('theme', 'guide', {'theme': to, 'changes': const <String>[], 'replay': true});
    state = ThemeGuide(theme: to, lines: tourFor(themeById(to)));
  }

  void close() => state = null;

  @visibleForTesting
  void showForTest(ThemeGuide g) => state = g;
}

/// What moved on the rider's own theme in an update (`PrefsKeys.themeMoved`,
/// decided at start): Classic's quick controls left the right edge for a
/// pull from the top. Told once by the guide card; closed with Got it.
final themeMovedProvider = NotifierProvider<ThemeMoved, ThemeGuide?>(ThemeMoved.new);

class ThemeMoved extends Notifier<ThemeGuide?> {
  /// Classic's host choices until its quick controls moved to the top
  /// (0.4.0-beta.1 and before): what its riders knew.
  static const classicBefore = HostChoices(shade: ShadeStyle());

  @override
  ThemeGuide? build() {
    final id = PrefsService.getString(PrefsKeys.themeMoved, '');
    if (id != classicTheme.id) return null;
    if (classicTheme.host.changesFrom(classicBefore).isEmpty) return null;
    return ThemeGuide(theme: id, lines: tourFor(classicTheme, before: classicBefore), moved: true);
  }

  void seen() {
    final g = state;
    if (g == null) return;
    PrefsService.setString(PrefsKeys.themeMoved, '');
    logEvent('theme', 'guide', {'theme': g.theme, 'changes': [for (final c in classicTheme.host.changesFrom(classicBefore)) c.name], 'moved': true});
    state = null;
  }
}

/// The moved guide may be up now: the dash calm (as for What's new), no
/// update notes or theme card still waiting, and the rider still on that
/// theme. Moving off or a lock hides it until the next calm stop.
final themeMovedShownProvider = Provider<ThemeGuide?>((ref) {
  final g = ref.watch(themeMovedProvider);
  if (g == null || ref.watch(storedThemeIdProvider) != g.theme) return null;
  if (ref.watch(whatsNewPendingProvider) != null || ref.watch(themeOfferProvider) != null) return null;
  return ref.watch(homeCalmProvider) ? g : null;
});

/// The guide's line for one host entry, from where [h] puts it: the gesture
/// or key first, then what it gives.
String hintFor(HostChange c, HostChoices h) {
  const shade = 'quick controls, Wi-Fi, Bluetooth, brightness';
  return switch (c) {
    HostChange.statusStrip => switch (h.statusStrip) {
        StripEdge.bottom => 'Status bar: along the bottom, with the clock, Apps and Settings',
        StripEdge.top => 'Status bar: along the top',
      },
    HostChange.quickControls => switch (h.quickControls) {
        QuickControlsPull.topPull => 'Pull down from the top: ${h.shade != null ? shade : 'quick controls'}',
        QuickControlsPull.topRightPull => 'Pull down on the right of the top bar: quick controls',
        QuickControlsPull.rightEdge => 'Swipe in from the right edge, or tap its handle: ${h.shade != null ? shade : 'quick controls'}',
      },
    HostChange.appsEntry => '${[
        if (h.appsEntry.contains(AppsEntry.swipeUp)) 'Swipe up from the bottom',
        if (h.appsEntry.contains(AppsEntry.clusterKey)) h.appsEntry.length > 1 ? 'APPS' : 'APPS on the dash',
      ].join(', or ')}: your apps',
    HostChange.nav => switch (h.nav) {
        NavPlacement.cluster => 'Navigation: the next turn shows on the dash',
        NavPlacement.bar => 'Navigation: the next turn shows in a bar at the bottom',
      },
  };
}
