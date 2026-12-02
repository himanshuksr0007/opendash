import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../engine/theme_api.dart';
import 'wild_parts.dart';

class WildCluster extends StatelessWidget {
  const WildCluster(this.kit, {super.key});

  static const pagesId = 'wild-mood-data';
  final ClusterKit kit;

  @override
  Widget build(BuildContext context) {
    final p = kit.palette;
    return Stack(
      key: const ValueKey('wild-cluster'),
      children: [
        Positioned(
          left: 493,
          top: 174,
          width: 294,
          height: 294,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(p.inkLift, p.brand, p.isLight ? 0.10 : 0.09)!,
                  p.ink.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: WildLayout.artwork,
          child: const WildArtwork('ride', key: ValueKey('wild-ride-art')),
        ),
        Positioned.fromRect(
          rect: WildLayout.hero,
          child: kit.hero((context, hero) {
            final unavailable = hero.speed == null;
            final color = hero.kind == HeroKind.reverse || unavailable
                ? p.warning
                : p.bone;
            final sub = switch (hero.kind) {
              _ when unavailable => 'Speed unavailable',
              HeroKind.speed => hero.unit.toLowerCase(),
              HeroKind.reverse =>
                '${hero.speed ?? '—'} ${hero.unit.toLowerCase()} · REVERSE',
              _ => hero.wordText ?? '',
            };
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      unavailable ? '—' : hero.text,
                      key: const ValueKey('wild-speed'),
                      style: wildText(148, color),
                    ),
                  ),
                ),
                Text(
                  sub,
                  key: const ValueKey('wild-speed-unit'),
                  maxLines: 1,
                  style: wildText(24, unavailable ? p.bone : p.ash),
                ),
                if (hero.kind == HeroKind.speed &&
                    !unavailable &&
                    hero.wordText != null)
                  Text(
                    hero.wordText!,
                    maxLines: 1,
                    style: wildText(20, p.bone),
                  ),
              ],
            );
          }),
        ),
        Positioned(
          left: 93,
          top: WildLayout.leftMetricsTop,
          width: 232,
          child: kit.ride(
            (context, v) => WildMetricPair(
              first: WildMetric(
                label: 'MOTOR',
                value: wildTemp(v.motor, v.tempUnit),
                palette: p,
                icon: Icons.memory_outlined,
                level: v.motorLevel,
              ),
              second: WildMetric(
                label: 'BATTERY',
                value: wildTemp(v.pack, v.tempUnit),
                palette: p,
                battery: true,
                level: v.packLevel,
              ),
            ),
          ),
        ),
        Positioned(
          left: 930,
          top: WildLayout.performanceTop,
          child: kit.pages(
            id: pagesId,
            size: const Size(265, 220),
            children: [
              kit.hero(
                (context, h) => kit.motor(
                  (context, v) => Center(
                    child: WildMetric(
                      label: 'TORQUE',
                      value: h.speed == null ? '—' : '${v.torque} Nm',
                      palette: p,
                      icon: Icons.bolt_outlined,
                    ),
                  ),
                ),
              ),
              kit.ride(
                (context, v) => Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    kit.tripReset(
                      (context, atStop) => Align(
                        alignment: Alignment.centerLeft,
                        child: WildMetric(
                          label: 'TRIP',
                          value: '${v.trip} ${v.distanceUnit}',
                          palette: p,
                          icon: atStop ? Icons.refresh : null,
                        ),
                      ),
                    ),
                    WildMetric(
                      label: 'ODOMETER',
                      value: v.odo == null ? '—' : '${v.odo} ${v.distanceUnit}',
                      palette: p,
                    ),
                  ],
                ),
              ),
            ],
            dot: (context, active) => DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? p.bone : p.ash,
              ),
              child: SizedBox.square(dimension: active ? 10 : 8),
            ),
          ),
        ),
        Positioned(left: 92, top: 502, child: kit.classic.resumeProjection()),
        Positioned(
          left: 930,
          width: 266,
          top: 468,
          height: 80,
          child: kit.nav(
            (context, nav) => nav.active
                ? Row(
                    children: [
                      kit.turnArrow(nav.instruction, color: p.brand, size: 45),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nav.distance,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: wildText(24, p.bone),
                            ),
                            Text(
                              nav.instruction,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: wildText(20, p.ash),
                            ),
                          ],
                        ),
                      ),
                      kit.navClose(),
                    ],
                  )
                : kit.media(
                    (context, m) => m.hasTrack
                        ? kit.mediaTransport(
                            style: ControlStyle(foreground: p.bone),
                          )
                        : const SizedBox.shrink(),
                  ),
          ),
        ),
        Positioned(
          left: 440,
          top: 158,
          child: kit.modePicker(
            size: const Size(400, 420),
            shape: RowShape.rounded,
          ),
        ),
      ],
    );
  }
}
