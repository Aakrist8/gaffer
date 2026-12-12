import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/models/player.dart';

/// Original geometric club badge — no crests, no licensed artwork.
/// Monochrome by design so the eight clubs differ in shape, not in random
/// colours scattered across the UI.
class ClubBadge extends StatelessWidget {
  const ClubBadge({
    super.key,
    required this.club,
    this.size = 40,
    this.showShort = true,
  });

  final Club club;
  final double size;
  final bool showShort;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: club.name,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: GafferColors.surfaceHigh,
          borderRadius: BorderRadius.circular(size * 0.24),
          border: Border.all(color: GafferColors.outline),
        ),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Text(
                  club.shortName.length >= 2
                      ? club.shortName.substring(0, 2)
                      : club.shortName,
                  style: TextStyle(
                    color: GafferColors.steel,
                    fontSize: size * 0.30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    height: 1,
                  ),
                ),
              ),
            ),
            Container(
              height: 2,
              color: GafferColors.lime.withValues(alpha: 0.55),
            ),
            if (showShort)
              Padding(
                padding: EdgeInsets.symmetric(vertical: size * 0.06),
                child: Text(
                  club.shortName,
                  style: TextStyle(
                    color: GafferColors.muted,
                    fontSize: size * 0.18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    height: 1,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
