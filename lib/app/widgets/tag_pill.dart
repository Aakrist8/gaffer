import 'package:flutter/material.dart';

import '../theme.dart';

enum TagTone { neutral, lime, warning, danger }

/// Small uppercase status chip.
class TagPill extends StatelessWidget {
  const TagPill(this.label, {super.key, this.tone = TagTone.neutral});

  final String label;
  final TagTone tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      TagTone.lime => (
        GafferColors.lime,
        GafferColors.lime.withValues(alpha: 0.12),
      ),
      TagTone.warning => (
        GafferColors.warning,
        GafferColors.warning.withValues(alpha: 0.12),
      ),
      TagTone.danger => (
        GafferColors.danger,
        GafferColors.danger.withValues(alpha: 0.12),
      ),
      TagTone.neutral => (GafferColors.muted, GafferColors.surfaceHigh),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }
}
