import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/models/player.dart';
import 'club_badge.dart';

/// Footballer card: large rating, position, club badge, six attribute bars.
///
/// Players rated 88+ get the elite treatment — lime edge, larger rating,
/// diagonal sheen — so legends read instantly in a draft board. No club
/// colours, no purple-blue gradients, no glassmorphism.
class PlayerCard extends StatelessWidget {
  const PlayerCard({
    super.key,
    required this.player,
    required this.club,
    this.selected = false,
    this.onTap,
    this.compact = false,
  });

  final Player player;
  final Club? club;
  final bool selected;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final elite = player.isElite;
    final accent = elite ? GafferColors.lime : GafferColors.steel;
    final radius = BorderRadius.circular(18);

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected
                ? GafferColors.lime
                : elite
                ? GafferColors.lime.withValues(alpha: 0.55)
                : GafferColors.outline,
            width: selected || elite ? 1.4 : 1,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: elite
                ? [const Color(0xFF262E1E), GafferColors.surface]
                : [GafferColors.surface, GafferColors.background],
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Stack(
            children: [
              if (elite)
                Positioned(
                  right: -28,
                  top: -28,
                  child: Transform.rotate(
                    angle: 0.6,
                    child: Container(
                      width: 90,
                      height: 26,
                      color: GafferColors.lime.withValues(alpha: 0.10),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(compact ? 12 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${player.overall}',
                              style: TextStyle(
                                color: accent,
                                fontSize: compact ? 34 : 44,
                                fontWeight: FontWeight.w900,
                                height: 0.95,
                                letterSpacing: -1,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                player.position,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        if (club != null)
                          ClubBadge(club: club!, size: compact ? 32 : 38),
                        if (selected) ...[
                          const SizedBox(width: 8),
                          Icon(
                            Icons.check_circle,
                            size: 20,
                            color: GafferColors.lime,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      player.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: GafferColors.ink,
                        fontSize: compact ? 15 : 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (club != null) club!.name,
                        player.nation,
                        player.era,
                        if (player.isLegend) 'Legend',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: GafferColors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 14),
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      _AttributeBars(
                        attributes: player.attributes,
                        accent: accent,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Icon(
                            Icons.payments_outlined,
                            size: 13,
                            color: GafferColors.muted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '€${player.marketValueM.toStringAsFixed(0)}m',
                            style: const TextStyle(
                              color: GafferColors.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          if (elite)
                            const Text(
                              'ELITE',
                              style: TextStyle(
                                color: GafferColors.lime,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.4,
                              ),
                            )
                          else if (player.isLegend)
                            const Text(
                              'LEGEND',
                              style: TextStyle(
                                color: GafferColors.steel,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.4,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttributeBars extends StatelessWidget {
  const _AttributeBars({required this.attributes, required this.accent});

  final Attributes attributes;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final values = attributes.values;
    return Column(
      children: [
        for (var i = 0; i < 6; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: _Bar(
                    label: Attributes.labels[i],
                    value: values[i],
                    accent: accent,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _Bar(
                    label: Attributes.labels[i + 1],
                    value: values[i + 1],
                    accent: accent,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.accent});

  final String label;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 26,
          child: Text(
            label,
            style: const TextStyle(
              color: GafferColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        SizedBox(
          width: 22,
          child: Text(
            '$value',
            style: const TextStyle(
              color: GafferColors.ink,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: value / 99,
              minHeight: 4,
              backgroundColor: GafferColors.surfaceHigh,
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
        ),
      ],
    );
  }
}
