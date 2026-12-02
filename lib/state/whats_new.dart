import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants.dart';
import '../models/release_notes.dart';
import '../providers/mock_provider.dart';
import '../screens/diagnostics/diagnostics_screen.dart' show diagTabProvider, DiagTab;
import '../services/analytics_logger.dart';
import '../services/prefs_service.dart';
import '../themes/engine/theme_api.dart';
import '../themes/registry.dart';
import 'access_state.dart';
import 'active_theme.dart';
import 'alert_state.dart';
import 'apps_state.dart';
import 'control_panel.dart';
import 'crash_recovery.dart';
import 'greeting_state.dart';
import 'media_state.dart';
import 'ota_state.dart';
import 'passcode_gate.dart';
import 'prompt_surface.dart';
import 'riding_lockout.dart';
import 'riding_settings.dart';
import 'safety_screen.dart';
import 'scooter_capabilities.dart';
import 'screen_state.dart';
import 'settings_state.dart';
import 'theme_offer.dart';
import 'theme_states.dart';
import 'theme_trial.dart';
import 'widget_panel_state.dart';

/// The notes of an update the rider has not closed yet; null on a fresh
/// install, and once closed (`PrefsKeys.whatsNewSeen`).
///
/// It carries a theme the update brought: while it is pending the theme
/// card stays down, its themes line is the offer, and closing it answers
/// the offer, so one update never asks twice in a row.
final whatsNewPendingProvider = NotifierProvider<WhatsNew, ReleaseNotes?>(WhatsNew.new);

/// The version What's New reads its notes for: the app's own, except that
/// tests pin it to a version whose notes they are written against. Anything
/// that reads the notes of "this version" reads it here.
String whatsNewVersion = appVersion;

class WhatsNew extends Notifier<ReleaseNotes?> {
  /// Once per start, before anything of this run is stored: an install that
  /// ran before has seen no notes ("0"); a fresh install has nothing to be
  /// told and starts at this version.
  static void decideSeen() {
    if (PrefsService.has(PrefsKeys.whatsNewSeen)) return;
    PrefsService.setString(PrefsKeys.whatsNewSeen, _ranBefore() ? '0' : whatsNewVersion);
  }

  /// A fresh install's first start: nothing decided yet and no sign of an
  /// earlier run (counted, welcomed, a look stored). Read before
  /// [decideSeen] stores anything.
  static bool firstStart() => !PrefsService.has(PrefsKeys.whatsNewSeen) && !_ranBefore();

  static bool _ranBefore() =>
      PrefsService.getBool(PrefsKeys.usagePingCounted, false) ||
      PrefsService.getBool(PrefsKeys.accessWelcomed, false) ||
      PrefsService.has(PrefsKeys.theme) ||
      PrefsService.has(PrefsKeys.themeChoice) ||
      PrefsService.has(PrefsKeys.themeSeen);

  @override
  ReleaseNotes? build() {
    if (!PrefsService.has(PrefsKeys.whatsNewSeen)) return null;
    final notes = notesFor(whatsNewVersion);
    if (notes == null) return null;
    return compareVersions(notes.version, PrefsService.getString(PrefsKeys.whatsNewSeen, whatsNewVersion)) > 0 ? notes : null;
  }

  bool _cardLogged = false;

  /// Logged once a run, however often a ride hides it and a stop brings it back.
  void cardShown() {
    final notes = state;
    if (notes == null || _cardLogged) return;
    _cardLogged = true;
    logEvent('whats_new', 'shown', {'version': notes.version, 'via': 'card'});
  }

  /// The card's own close, without opening the list.
  void dismiss() {
    final notes = state;
    if (notes == null) return;
    logEvent('whats_new', 'dismissed', {'version': notes.version, 'via': 'card'});
    seen();
  }

  /// Closed: stored, the way back dropped, and a theme the update brought
  /// that was not tried is answered "Not now" (its dot on Settings → Display).
  void seen() {
    ref.read(whatsNewVisitProvider.notifier).clear();
    if (state == null) return;
    PrefsService.setString(PrefsKeys.whatsNewSeen, whatsNewVersion);
    state = null;
    ref.read(themeOfferProvider.notifier).notNow();
  }
}

/// The lines to show for [notes]: a theme on offer that the notes do not
/// mention gets a line of its own at the top, and a line for something
/// [scooter] lacks is left out.
/// Several on offer at once are one line to the theme list, unless the
/// notes already have one.
List<ReleaseNote> linesFor(ReleaseNotes notes, List<String> offered, ScooterCapabilities scooter) => [
      if (offered.length == 1 && !notes.items.any((n) => n.showMe == ShowMe.tryTheme && n.theme == offered.single))
        ReleaseNote('theme-${offered.single}', 'Theme: ${themeById(offered.single).name}. Try it for ${ThemeTrialNotifier.length} seconds.',
            kind: NoteKind.added, showMe: ShowMe.tryTheme, theme: offered.single),
      if (offered.length > 1 && !notes.items.any((n) => n.showMe == ShowMe.themes))
        ReleaseNote('themes-new', '${offered.length} new themes to try: ${themeById(offered.first).name} and more, in Settings → Display.',
            kind: NoteKind.added, showMe: ShowMe.themes),
      for (final n in notes.items)
        if (switch (n.needs) {
          null => true,
          NoteNeed.customRide => scooter.customRide,
          NoteNeed.lowBatteryAck => scooter.lowBatteryAck,
        })
          n,
    ];

final whatsNewLinesProvider = Provider.family<List<ReleaseNote>, ReleaseNotes>(
    (ref, notes) => linesFor(notes, ref.watch(themeOfferBatchProvider), ref.watch(scooterCapabilitiesProvider)));

/// Lines with somewhere to go here that the rider has not opened.
final whatsNewLeftProvider = Provider.family<int, ReleaseNotes>((ref, notes) {
  final visit = ref.watch(whatsNewVisitProvider);
  final here = ref.watch(showMeHereProvider);
  return ref
      .watch(whatsNewLinesProvider(notes))
      .where((n) => showMeLabel(n, here) != null && !(visit?.of(notes).contains(n.id) ?? false))
      .length;
});

/// What decides whether a Show me has anything to show: the rider's kept
/// theme, the themes they may pick, the theme on screen, True Range, and
/// DIY mode as the scooter has sent it.
typedef ShowMeHere = ({String kept, Set<String> selectable, DashSkin skin, bool trueRange, bool customRide});

final showMeHereProvider = Provider<ShowMeHere>((ref) => (
      kept: ref.watch(storedThemeIdProvider),
      selectable: {for (final t in ref.watch(discoverableThemesProvider)) t.id},
      skin: ref.watch(activeSkinProvider),
      trueRange: ref.watch(ridingSettingsProvider.select((s) => s.isOn(RidingFeature.predictedRange))),
      customRide: ref.watch(vehicleProvider.select((v) => v.customRide.known)),
    ));

/// The label of a line's key, or null when tapping it would not land on
/// what the line says ([act]); then the line has no key.
String? showMeLabel(ReleaseNote n, ShowMeHere here) => switch (n.showMe) {
      null => null,
      // On the theme already: it is what the rider is looking at.
      // Beta, withdrawn or on an unknown channel: the trial would refuse it.
      ShowMe.tryTheme => here.kept == n.theme || !here.selectable.contains(n.theme) ? null : 'Try ${themeById(n.theme!).name}',
      // Only with a theme to try there: on stable, a beta one is not listed.
      ShowMe.themes => here.selectable.any((t) => t != here.kept && t != classicTheme.id) ? 'Show me' : null,
      ShowMe.tripPage => here.skin.tour?.panel?.trip == null ? null : 'Show me',
      // Its figures are in Diagnostics only while it is on.
      ShowMe.trueRange => here.trueRange ? 'Show me' : null,
      ShowMe.customRide => here.customRide ? 'Show me' : null,
      // The line says "pull down from the top".
      ShowMe.quickControls => here.skin.host.quickControls == QuickControlsPull.rightEdge ? null : 'Show me',
      ShowMe.connectivity => 'Show me',
      ShowMe.memory => 'Show me',
      ShowMe.apps => 'Show me',
    };

/// The card at a stop: an update's notes not yet closed, the dash on our own
/// screen with nothing else open, unlocked, proven stopped, and nothing
/// asking for the rider's attention.
final whatsNewCardProvider = Provider<ReleaseNotes?>((ref) {
  final notes = ref.watch(whatsNewPendingProvider);
  if (notes == null || ref.watch(whatsNewListProvider) != null || ref.watch(whatsNewVisitProvider) != null) return null;
  return ref.watch(homeCalmProvider) ? notes : null;
});

/// The lines a Show me has opened from a list the rider has not closed:
/// the list is left for a look and comes back, as a link in a list does.
class WhatsNewVisit {
  const WhatsNewVisit(this.notes, this.ids);
  final ReleaseNotes notes;
  final Set<String> ids;

  Set<String> of(ReleaseNotes n) => identical(n, notes) ? ids : const {};
}

/// Kept as `version|id,id` so a restart keeps the ticks and the way
/// back; closing the list (the version seen) clears it.
final whatsNewVisitProvider = NotifierProvider<WhatsNewVisits, WhatsNewVisit?>(WhatsNewVisits.new);

class WhatsNewVisits extends Notifier<WhatsNewVisit?> {
  @override
  WhatsNewVisit? build() {
    final notes = ref.read(whatsNewPendingProvider);
    final saved = PrefsService.getString(PrefsKeys.whatsNewVisited, '');
    final bar = saved.indexOf('|');
    if (notes == null || bar < 0 || saved.substring(0, bar) != notes.version) return null;
    final ids = saved.substring(bar + 1).split(',').where((i) => i.isNotEmpty).toSet();
    return ids.isEmpty ? null : WhatsNewVisit(notes, ids);
  }

  void add(ReleaseNotes notes, String id) {
    state = WhatsNewVisit(notes, {...?state?.of(notes), id});
    PrefsService.setString(PrefsKeys.whatsNewVisited, '${notes.version}|${state!.ids.join(',')}');
  }

  void clear() {
    state = null;
    PrefsService.remove(PrefsKeys.whatsNewVisited);
  }
}

/// The way back to the list after a Show me: once the place it opened is
/// closed or done with and the dash is calm, the same gate as the card's.
/// A lock or a ride puts it off to the next calm stop.
final whatsNewReturnProvider = Provider<WhatsNewVisit?>((ref) {
  final visit = ref.watch(whatsNewVisitProvider);
  if (visit == null || ref.watch(whatsNewListProvider) != null) return null;
  return ref.watch(homeCalmProvider) ? visit : null;
});

/// The dash on our own screen with nothing else open, unlocked, proven
/// stopped, and nothing asking for the rider's attention: where a card
/// about the app itself may come up. A theme taken off is told first.
final homeCalmProvider = Provider<bool>((ref) => ref.watch(homeQuietProvider) && ref.watch(themeWithdrawalProvider) == null);

/// [homeCalmProvider] before the "taken off" dialog: the gate that dialog
/// itself goes by.
final homeQuietProvider = Provider<bool>((ref) {
  final home = switch (ref.watch(screenStateProvider)) {
        ScreenState.parked || ScreenState.ready => true,
        _ => false,
      } &&
      !ref.watch(settingsScreenOpenProvider) &&
      !ref.watch(appLauncherOpenProvider) &&
      !ref.watch(diagnosticsOpenProvider) &&
      !ref.watch(btScreenOpenProvider) &&
      !ref.watch(otaScreenOpenProvider) &&
      !ref.watch(controlPanelOpenProvider);
  final calm = ref.watch(vehicleProvider.select((v) => !v.locked && v.provenStopped)) &&
      !ref.watch(ridingLockoutProvider) &&
      ref.watch(ownScreenVisibleProvider) &&
      ref.watch(visibleAlertsProvider.select((a) => a.isEmpty)) &&
      ref.watch(safetyScreenProvider.select((s) => s.screen == null)) &&
      ref.watch(themeTrialProvider) == null &&
      ref.watch(themeGuideProvider) == null &&
      ref.watch(greetingProvider) == null &&
      ref.watch(accessProvider.select((a) => a.request == null)) &&
      !ref.watch(passcodeGateProvider.select((g) => g.open));
  return home && calm;
});

/// The list, open from the card or from Settings → About. It closes at a
/// lock, on the move, with our screen gone or a new session, and those
/// closes leave it unseen, so the card comes back at the next stop.
final whatsNewListProvider = NotifierProvider<WhatsNewList, ReleaseNotes?>(WhatsNewList.new);

class WhatsNewList extends Notifier<ReleaseNotes?> {
  @override
  ReleaseNotes? build() {
    autoCloseOverlay(ref, _drop);
    onOwnScreenLost(ref, _drop);
    return null;
  }

  void _drop() => state = null;

  bool get _canOpen => !ridingOrLocked(ref) && ref.read(ownScreenVisibleProvider);

  void open({required String via}) {
    final notes = ref.read(whatsNewVisitProvider)?.notes ?? ref.read(whatsNewPendingProvider) ?? notesFor(whatsNewVersion);
    if (notes == null || !_canOpen) return;
    logEvent('whats_new', 'shown', {'version': notes.version, 'via': via});
    state = notes;
  }

  /// Back from a Show me, where the rider left it.
  void reopen() {
    final notes = ref.read(whatsNewVisitProvider)?.notes;
    if (notes == null || !_canOpen) return;
    logEvent('whats_new', 'return', {'version': notes.version, 'left': ref.read(whatsNewLeftProvider(notes))});
    state = notes;
  }

  /// Closed by the rider: seen, and no way back offered.
  void close() {
    final notes = state;
    if (notes == null) return;
    logEvent('whats_new', 'dismissed', {'version': notes.version, 'via': 'list'});
    state = null;
    ref.read(whatsNewPendingProvider.notifier).seen();
  }

  /// A Show me: a detour, not a close. The line is marked, the notes stay
  /// unseen, and [whatsNewReturnProvider] brings the rider back.
  void act(ReleaseNote n) {
    final notes = state;
    if (notes == null || ridingOrLocked(ref)) return;
    logEvent('whats_new', 'action', {'version': notes.version, 'item': n.id});
    ref.read(whatsNewVisitProvider.notifier).add(notes, n.id);
    state = null;
    switch (n.showMe) {
      case ShowMe.tryTheme:
        _home();
        if (ref.read(themeOfferProvider) == n.theme) {
          ref.read(themeOfferProvider.notifier).tryIt(source: 'whats_new');
        } else {
          ref.read(themeTrialProvider.notifier).start(n.theme!, source: 'whats_new');
        }
      case ShowMe.themes:
        ref.read(diagnosticsOpenProvider.notifier).close();
        if (ref.read(themeOfferProvider) != null) {
          ref.read(themeOfferProvider.notifier).seeAll();
        } else {
          openThemeList(ref);
        }
      case ShowMe.tripPage:
        _home();
        final panel = ref.read(activeSkinProvider).tour?.panel;
        if (panel?.trip case final page?) {
          if (panel!.id == ClassicParts.widgetPagesId) {
            // Already there: no turn (a set swung the panel 2 → 1 → 2, owner's log).
            if (ref.read(widgetPageProvider) != page) ref.read(widgetPageProvider.notifier).set(page);
          } else {
            ref.read(clusterPageRequestProvider.notifier).show(panel.id, page);
          }
        }
      case ShowMe.trueRange:
        ref.read(diagTabProvider.notifier).set(DiagTab.battery);
        ref.read(diagnosticsOpenProvider.notifier).open();
      case ShowMe.customRide:
        _settings(SettingsSection.riding);
      case ShowMe.quickControls:
        // As a pull from the top: at a stop only (refused above), and the
        // way back comes once it is closed ([homeCalmProvider]).
        _home();
        ref.read(controlPanelOpenProvider.notifier).open();
      case ShowMe.connectivity:
        _settings(SettingsSection.connectivity);
      case ShowMe.memory:
        ref.read(diagTabProvider.notifier).set(DiagTab.memory);
        ref.read(diagnosticsOpenProvider.notifier).open();
      case ShowMe.apps:
        _home();
        ref.read(appLauncherOpenProvider.notifier).open();
      case null:
        break;
    }
  }

  void _home() {
    ref.read(settingsScreenOpenProvider.notifier).close();
    ref.read(diagnosticsOpenProvider.notifier).close();
  }

  void _settings(SettingsSection s) {
    ref.read(diagnosticsOpenProvider.notifier).close();
    ref.read(settingsScreenOpenProvider.notifier).open();
    ref.read(settingsSectionProvider.notifier).set(s);
  }
}
