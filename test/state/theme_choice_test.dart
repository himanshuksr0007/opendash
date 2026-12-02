import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opendash/services/prefs_service.dart';
import 'package:opendash/state/theme_choice.dart';
import 'package:opendash/state/theme_state.dart';
import 'package:opendash/theme/dash_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  await PrefsService.init();
}

Map<String, Object?> stored() => jsonDecode(PrefsService.getString(PrefsKeys.themeChoice, '{}')) as Map<String, Object?>;

void main() {
  tearDown(PrefsService.resetForTest);

  group('a rider updating from a build before themes', () {
    test('a legacy Wild Mood selection becomes the registered skin', () async {
      await prefs({
        PrefsKeys.theme: 'Wild Mood',
        PrefsKeys.themeLastLight: 'Glacier Light',
        PrefsKeys.customAccent: jsonEncode({'SPORT': 0xFF112233}),
      });
      final choice = ThemeChoice.load();
      expect(choice.skin.id, 'wild-mood');
      expect(choice.shownPalette.sport, const Color(0xFF112233));
      expect(choice.switchTo('classic').day, 'glacier-light');
    });

    test('keeps their palette, accents and day and night choices', () async {
      await prefs({
        PrefsKeys.theme: 'Carbon GT',
        PrefsKeys.customAccent: jsonEncode({'SPORT': 0xFF112233, 'BOGUS': 1}),
        PrefsKeys.themeLastLight: 'Glacier Light',
        PrefsKeys.themeLastDark: 'Midnight',
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);

      final shown = c.read(themeProvider);
      expect(shown.name, 'Carbon GT');
      expect(shown.sport, const Color(0xFF112233));
      expect(shown.eco, DashTheme.carbonGt.eco);
      final styles = c.read(dayNightStylesProvider);
      // The palette on screen is its side's choice, as it always was.
      expect(styles.night.name, 'Carbon GT');
      expect(styles.day.name, 'Glacier Light');

      expect(stored(), {
        'v': 1,
        'theme': 'classic',
        'palette': 'carbon-gt',
        'day': 'glacier-light',
        'night': 'carbon-gt',
        'overrides': {
          'accents': {'SPORT': 0xFF112233},
        },
      });
    });

    test('a fresh install starts on Light, as before', () async {
      await prefs({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(themeProvider), DashTheme.light);
      expect(c.read(dayNightStylesProvider).night, DashTheme.dark);
      expect(stored()['palette'], 'light');
    });

    test('a name no palette has falls back to Light, and the old keys are left alone', () async {
      await prefs({PrefsKeys.theme: 'Gone', PrefsKeys.customAccent: 'not json'});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(themeProvider), DashTheme.light);
      expect(PrefsService.getString(PrefsKeys.theme, ''), 'Gone');
    });
  });

  test('once stored, the choice is what is read, not the old keys', () async {
    await prefs({PrefsKeys.theme: 'Ember'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(themeProvider.notifier).setTheme(DashTheme.neonPulse);
    c.read(themeProvider.notifier).setAccent('ECO', const Color(0xFF00FF00));
    expect(PrefsService.getString(PrefsKeys.theme, ''), 'Ember');

    final again = ProviderContainer();
    addTearDown(again.dispose);
    expect(again.read(themeProvider).name, 'Neon Pulse');
    expect(again.read(themeProvider).eco, const Color(0xFF00FF00));
  });

  test('switching palettes drops the accents', () async {
    await prefs({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(themeProvider.notifier).setAccent('ECO', const Color(0xFF00FF00));
    c.read(themeProvider.notifier).setTheme(DashTheme.ember);
    expect((stored()['overrides'] as Map)['accents'], isEmpty);
  });

  test('a stored choice naming an unknown theme or palette reads as defaults', () {
    final c = ThemeChoice.fromJson({'v': 1, 'theme': 'nope', 'palette': 'x', 'day': 'dark', 'night': 'light'})!;
    expect(c.theme, 'classic');
    expect(c.palette, 'dark');
    expect(c.day, 'light');
    expect(c.night, 'dark');
    expect(ThemeChoice.fromJson({'theme': 'classic'}), isNull);
  });
}
