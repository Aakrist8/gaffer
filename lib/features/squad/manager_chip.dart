import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../app/widgets/club_badge.dart';
import '../../data/models/player.dart';
import 'managers.dart';

/// Pinned at the top-right outside the pitch once a manager is chosen.
class ManagerChip extends StatelessWidget {
  const ManagerChip({
    super.key,
    required this.manager,
    required this.club,
    this.bonus,
  });

  final GafferManager manager;
  final Club? club;
  final int? bonus;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: GafferColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GafferColors.lime.withValues(alpha: 0.55)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (club != null) ...[
            ClubBadge(club: club!, size: 30, showShort: false),
            const SizedBox(width: 9),
          ],
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                manager.name,
                style: const TextStyle(
                  color: GafferColors.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                bonus == null ? 'Manager' : 'Manager · +$bonus chemistry',
                style: TextStyle(
                  color: bonus == null || bonus == 0
                      ? GafferColors.muted
                      : GafferColors.lime,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
