import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Name wheel for draft-order reveal. Segments are drawn for
/// [displayIds] at [rotation]; labels are looked up via [nameFor].
/// The server already decided the order — this wheel only reveals it,
/// one landed segment at a time.
class OrderWheel extends StatelessWidget {
  const OrderWheel({
    super.key,
    required this.displayIds,
    required this.nameFor,
    required this.rotation,
    this.highlightIndex = -1,
    this.size = 360,
  });

  final List<String> displayIds;
  final String Function(String id) nameFor;
  final double rotation;
  final int highlightIndex;
  final double size;

  static const _segmentColors = [
    Color(0xFF232927),
    Color(0xFF2E3B34),
    Color(0xFF1B2420),
    Color(0xFF36443C),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _WheelPainter(
              labels: displayIds.map(nameFor).toList(),
              rotation: rotation,
              highlightIndex: highlightIndex,
              segmentColors: _segmentColors,
            ),
          ),
          // Pointer at the top — the landed segment aligns here.
          Positioned(
            top: -14,
            child: Icon(
              Icons.arrow_drop_down,
              size: 46,
              color: GafferColors.lime,
            ),
          ),
          // Hub.
          Container(
            width: size * 0.24,
            height: size * 0.24,
            decoration: const BoxDecoration(
              color: GafferColors.background,
              shape: BoxShape.circle,
              border: Border.fromBorderSide(
                BorderSide(color: GafferColors.outline, width: 2),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              'GAFFER',
              style: TextStyle(
                color: GafferColors.steel,
                fontSize: size * 0.045,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter({
    required this.labels,
    required this.rotation,
    required this.highlightIndex,
    required this.segmentColors,
  });

  final List<String> labels;
  final double rotation;
  final int highlightIndex;
  final List<Color> segmentColors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Rim.
    final rim = Paint()
      ..color = GafferColors.background
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius + 3, rim);
    final rimStroke = Paint()
      ..color = GafferColors.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, radius + 3, rimStroke);

    if (labels.isEmpty) {
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = GafferColors.surfaceHigh,
      );
      return;
    }

    final seg = 2 * math.pi / labels.length;
    const startOffset = -math.pi / 2; // first segment starts at top

    for (var i = 0; i < labels.length; i++) {
      final start = rotation + startOffset + i * seg;
      final isHighlight = i == highlightIndex;
      final fill = Paint()
        ..color = isHighlight
            ? GafferColors.lime
            : segmentColors[i % segmentColors.length]
        ..style = PaintingStyle.fill;
      canvas.drawArc(rect, start, seg, true, fill);

      // Separator.
      final sep = Paint()
        ..color = GafferColors.background.withValues(alpha: 0.65)
        ..strokeWidth = 2;
      canvas.drawLine(
        center,
        Offset(
          center.dx + radius * math.cos(start),
          center.dy + radius * math.sin(start),
        ),
        sep,
      );

      // Label along the segment bisector.
      final mid = start + seg / 2;
      final fontSize = labels.length > 7 ? 11.0 : 14.0;
      final painter = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: isHighlight ? const Color(0xFF101311) : GafferColors.ink,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '...',
      )..layout(maxWidth: radius * 0.62);

      canvas.save();
      // Position on the bisector, then rotate to the nearest readable
      // orientation so left-half labels are not upside down.
      final labelR = radius * 0.62;
      final point = Offset(
        center.dx + labelR * math.cos(mid),
        center.dy + labelR * math.sin(mid),
      );
      var angle = mid % (2 * math.pi);
      if (angle > math.pi / 2 && angle < 3 * math.pi / 2) {
        angle += math.pi;
      }
      canvas.translate(point.dx, point.dy);
      canvas.rotate(angle);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) =>
      old.rotation != rotation ||
      old.highlightIndex != highlightIndex ||
      old.labels.join('|') != labels.join('|');
}
