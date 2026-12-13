import 'dart:math' as math;

import '../../data/models/player.dart';
import 'live_pitch.dart';

/// How a manager wants his team to move. Values are 0..1 except
/// [lineHeight] / [width] which run -1..1.
class ManagerStyle {
  const ManagerStyle({
    required this.press,
    required this.tempo,
    required this.lineHeight,
    required this.width,
  });

  /// How aggressively out-of-possession players jump to the ball.
  final double press;

  /// Speed of circulation/sway (idle possession cycle stays 3 min).
  final double tempo;

  /// Defensive line height: + high line, - low block.
  final double lineHeight;

  /// Pitch width: + touchline-hugging fullbacks/wingers, - narrow.
  final double width;

  static const balanced = ManagerStyle(
    press: 0.45,
    tempo: 0.5,
    lineHeight: 0,
    width: 0.2,
  );
}

ManagerStyle styleForManagerId(String? id) => switch (id) {
  'pep' => const ManagerStyle(
    press: 0.55,
    tempo: 0.65,
    lineHeight: 0.55,
    width: 0.7,
  ),
  'ancelotti' => const ManagerStyle(
    press: 0.4,
    tempo: 0.45,
    lineHeight: 0.1,
    width: 0.3,
  ),
  'ferguson' => const ManagerStyle(
    press: 0.9,
    tempo: 0.85,
    lineHeight: 0.45,
    width: 0.5,
  ),
  'paisley' => const ManagerStyle(
    press: 0.95,
    tempo: 0.8,
    lineHeight: 0.5,
    width: 0.4,
  ),
  'cruyff' => const ManagerStyle(
    press: 0.5,
    tempo: 0.55,
    lineHeight: 0.65,
    width: 0.9,
  ),
  'mourinho' => const ManagerStyle(
    press: 0.25,
    tempo: 0.3,
    lineHeight: -0.65,
    width: -0.1,
  ),
  'hitzfeld' => const ManagerStyle(
    press: 0.45,
    tempo: 0.5,
    lineHeight: 0,
    width: 0.2,
  ),
  'capello' => const ManagerStyle(
    press: 0.35,
    tempo: 0.35,
    lineHeight: -0.35,
    width: 0,
  ),
  'sacchi' => const ManagerStyle(
    press: 0.85,
    tempo: 0.7,
    lineHeight: 0.7,
    width: 0.3,
  ),
  'delbosque' => const ManagerStyle(
    press: 0.3,
    tempo: 0.25,
    lineHeight: -0.1,
    width: 0.4,
  ),
  _ => ManagerStyle.balanced,
};

/// Realistic per-player movement for the live pitch.
///
/// - Role: GK anchors near his goal and only tracks the ball sideways;
///   defenders hold/drop with the line, midfielders circulate,
///   forwards roam and press.
/// - Attributes: pace drives run amplitude, physical drives pressing reach.
/// - Manager style: pressing intensity, tempo, line height, width.
/// - [possessionBlend]: +1 my team has the ball right now, -1 theirs,
///   smoothly interpolated through 0 at turnover so shifts glide
///   instead of snapping.
Pt playerPositionAt({
  required Pt base,
  required String slotPos,
  required Player player,
  required Pt ball,
  required int nowMs,
  required bool isTeam1,
  required double possessionBlend,
  required ManagerStyle style,
}) {
  final dir = isTeam1 ? 1.0 : -1.0; // toward opponent goal
  final isGK = slotPos == 'GK';
  final isDef =
      slotPos == 'LB' ||
      slotPos == 'CB' ||
      slotPos == 'RB' ||
      slotPos == 'LWB' ||
      slotPos == 'RWB';
  final isMid = slotPos == 'CDM' || slotPos == 'CM' || slotPos == 'CAM';
  final isFwd =
      slotPos == 'LW' ||
      slotPos == 'RW' ||
      slotPos == 'ST' ||
      slotPos == 'LM' ||
      slotPos == 'RM';

  final phase = (fnv1a32(player.id) % 628) / 100.0;
  final paceFactor = player.attributes.pace / 100.0;
  var amp = 0.005 + paceFactor * 0.013;
  if (isFwd) amp *= 1.3;
  if (isGK) amp *= 0.22;
  // Slow, jogging-style drift (long smooth cycles), not jitter.
  final period = 1700 - style.tempo * 600;
  final swayX = math.sin(nowMs / period + phase) * amp;
  final swayY = math.cos(nowMs / (period * 1.3) + phase * 1.7) * amp * 0.85;

  // Team block shift by role + manager line height, smoothly blended
  // through turnovers via possessionBlend.
  final roleAdvance = isGK
      ? 0.0
      : isDef
      ? 0.018
      : isMid
      ? 0.042
      : 0.065;
  var shift = possessionBlend * roleAdvance * dir * (0.6 + style.tempo * 0.7);
  if (!isGK) {
    shift +=
        style.lineHeight *
        0.045 *
        dir *
        (isDef
            ? 1.0
            : isMid
            ? 0.7
            : 0.35);
  }

  // Width for wide players.
  var widthShift = 0.0;
  if (const {
    'LB',
    'RB',
    'LW',
    'RW',
    'LM',
    'RM',
    'LWB',
    'RWB',
  }.contains(slotPos)) {
    widthShift = (base.y - 0.5).sign * style.width * 0.06;
  }

  // Pull toward the ball.
  final dx = ball.x - base.x;
  final dy = ball.y - base.y;
  double pullX;
  double pullY;
  if (isGK) {
    pullX = dx * 0.02;
    pullY = dy * 0.30; // keeper tracks ball sideways on his line
  } else if (possessionBlend >= 0) {
    final support = 0.03 + 0.07 * possessionBlend.clamp(0.0, 1.0);
    pullX = dx * support;
    pullY = dy * support;
  } else {
    final physicalFactor = 0.6 + (player.attributes.physical / 100.0) * 0.7;
    final pressBase = isFwd
        ? 0.10 + 0.28 * style.press
        : isMid
        ? 0.07 + 0.20 * style.press
        : 0.04 + 0.08 * style.press;
    final scale =
        pressBase * physicalFactor * (-possessionBlend).clamp(0.0, 1.0);
    pullX = dx * scale;
    pullY = dy * scale;
  }

  // Strikers/wingers roam across the front.
  var roamY = 0.0;
  if (slotPos == 'ST' || slotPos == 'LW' || slotPos == 'RW') {
    roamY = math.sin(nowMs / 1400 + phase * 2.3) * 0.018;
  }

  return Pt(
    (base.x + swayX + pullX + shift).clamp(0.02, 0.98),
    (base.y + swayY + pullY + widthShift + roamY).clamp(0.03, 0.97),
  );
}
