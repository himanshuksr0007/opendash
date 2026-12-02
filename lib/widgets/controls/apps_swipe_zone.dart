import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/mock_provider.dart';
import '../../state/apps_state.dart';
import '../../state/riding_lockout.dart';
import '../../state/theme_state.dart';
import '../../theme/tokens.dart';
import '../indicators/trip_strip.dart';
import 'edge_swipe.dart';

/// The dashboard's bottom edge: a swipe up opens Apps, as the bottom edge
/// opens the app drawer on a phone. A drag of [EdgeSwipe.distance] opens
/// it however slowly, and so does a flick; taps on the trip strip
/// underneath (its reset button) still land. Apps refuses the swipe while
/// riding or locked, as it refuses its icon, and says so on the move. The
/// grab bar shows whenever the swipe would open Apps, as a phone's home
/// bar stays: hidden after the first few swipes, the owner lost track of
/// the gesture.
class AppsSwipeZone extends ConsumerWidget {
  const AppsSwipeZone({super.key, this.showHint = true});

  final bool showHint;

  /// The whole trip strip: taps pass through to it. The 28 px it used to be
  /// was 3 mm of glass.
  static const height = TripStrip.height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(uiThemeProvider);
    final hint =
        !ref.watch(ridingLockoutProvider) &&
        !ref.watch(vehicleProvider.select((v) => v.locked));
    return SizedBox(
      key: const ValueKey('apps-swipe-zone'),
      height: height,
      child: EdgeSwipe(
        target: 'apps-swipe-up',
        down: false,
        onSwipe: () {
          HapticFeedback.lightImpact();
          ref.read(appLauncherOpenProvider.notifier).openBySwipe();
        },
        child: showHint ? Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedOpacity(
            duration: DashMotion.normal,
            opacity: hint ? 1 : 0,
            child: Container(
              key: const ValueKey('apps-swipe-grabber'),
              width: 72,
              height: 4,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: theme.slate,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ) : const SizedBox.expand(),
      ),
    );
  }
}
