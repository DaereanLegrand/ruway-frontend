import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/design_tokens/app_colors.dart';

/// A gilt arch that frames the playbill header: a shallow arc, corner
/// fleurons, and a hairline rule. Paint-only, so it scales to any width.
class ProsceniumArch extends StatelessWidget {
  const ProsceniumArch({
    super.key,
    this.height = 96,
    this.color = AppColors.gilt,
  });

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _ProsceniumPainter(color)),
    );
  }
}

class _ProsceniumPainter extends CustomPainter {
  const _ProsceniumPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final inset = size.width * 0.06;
    final top = size.height * 0.5;
    final arch = Path()
      ..moveTo(inset, size.height - 6)
      ..quadraticBezierTo(
        size.width / 2,
        top - size.height * 0.34,
        size.width - inset,
        size.height - 6,
      );
    canvas.drawPath(arch, stroke);

    final inner = Path()
      ..moveTo(inset + 8, size.height - 12)
      ..quadraticBezierTo(
        size.width / 2,
        top - size.height * 0.24,
        size.width - inset - 8,
        size.height - 12,
      );
    canvas.drawPath(
      inner,
      Paint()
        ..color = color.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // Corner fleurons: three short strokes fanning out.
    void fleuron(Offset center, double direction) {
      for (var i = -1; i <= 1; i++) {
        final angle = direction + i * 0.42;
        final end = center + Offset(math.cos(angle), math.sin(angle)) * 10;
        canvas.drawLine(
          center,
          end,
          Paint()
            ..color = color.withValues(alpha: 0.85)
            ..strokeWidth = 1.1
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          end,
          1.1,
          Paint()..color = color.withValues(alpha: 0.9),
        );
      }
    }

    fleuron(Offset(inset, size.height - 6), -math.pi * 0.72);
    fleuron(Offset(size.width - inset, size.height - 6), -math.pi * 0.28);
  }

  @override
  bool shouldRepaint(_ProsceniumPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// The scalloped valance across the top of a screen — the theatre's
/// decorative fringe. Its scallops are drawn, not images.
class ScallopedValance extends StatelessWidget {
  const ScallopedValance({
    super.key,
    this.height = 22,
    this.color = AppColors.curtain,
  });

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _ValancePainter(color)),
    );
  }
}

class _ValancePainter extends CustomPainter {
  const _ValancePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scallops = math.max(4, (size.width / 58).floor());
    final width = size.width / scallops;
    final path = Path()..moveTo(0, 0);
    for (var i = 0; i < scallops; i++) {
      final left = i * width;
      path.quadraticBezierTo(
        left + width / 2,
        size.height * 1.25,
        left + width,
        0,
      );
    }
    path
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);

    // Tassel dots at each scallop seam.
    final dot = Paint()..color = AppColors.gilt.withValues(alpha: 0.55);
    for (var i = 0; i <= scallops; i++) {
      canvas.drawCircle(Offset(i * width, 2.5), 1.7, dot);
    }
  }

  @override
  bool shouldRepaint(_ValancePainter oldDelegate) => oldDelegate.color != color;
}

/// A double rule with a diamond in the middle — the divider above ACT/SCENE.
class PlaybillDivider extends StatelessWidget {
  const PlaybillDivider({
    super.key,
    this.color = AppColors.gilt,
    this.width = 132,
  });

  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 12,
      child: CustomPaint(painter: _DividerPainter(color)),
    );
  }
}

class _DividerPainter extends CustomPainter {
  const _DividerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final line = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 0.8;
    const gap = 12.0;
    canvas.drawLine(Offset(0, midY), Offset(size.width / 2 - gap, midY), line);
    canvas.drawLine(
      Offset(size.width / 2 + gap, midY),
      Offset(size.width, midY),
      line,
    );

    final diamond = Path()
      ..moveTo(size.width / 2, midY - 4)
      ..lineTo(size.width / 2 + 4, midY)
      ..lineTo(size.width / 2, midY + 4)
      ..lineTo(size.width / 2 - 4, midY)
      ..close();
    canvas.drawPath(diamond, Paint()..color = color.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(_DividerPainter oldDelegate) => oldDelegate.color != color;
}

/// A warm radial pool of light behind the speaking character's card.
class SpotlightScrim extends StatelessWidget {
  const SpotlightScrim({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 0.95,
          colors: [
            color.withValues(alpha: 0.20),
            color.withValues(alpha: reduceMotion ? 0.06 : 0.04),
            Colors.transparent,
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
      child: child,
    );
  }
}

/// Footlights along the bottom edge: a row of warm bulbs whose brightness
/// follows the current audio level.
class Footlights extends StatelessWidget {
  const Footlights({
    super.key,
    this.level = 0.0,
    this.color = AppColors.gilt,
    this.height = 14,
  });

  /// 0…1 audio level.
  final double level;

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _FootlightsPainter(
          color: color,
          level: reduceMotion ? 0.35 : level.clamp(0.0, 1.0),
        ),
      ),
    );
  }
}

class _FootlightsPainter extends CustomPainter {
  const _FootlightsPainter({required this.color, required this.level});

  final Color color;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(6, (size.width / 42).floor());
    final step = size.width / count;
    final radius = math.min(size.height * 0.34, 4.4);
    for (var i = 0; i < count; i++) {
      final center = Offset(step * (i + 0.5), size.height - radius - 1);
      final glow = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.5 * (0.35 + level)),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius * 4.2));
      canvas.drawCircle(center, radius * 4.2, glow);
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color.withValues(alpha: 0.55 + 0.45 * level),
      );
    }
  }

  @override
  bool shouldRepaint(_FootlightsPainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.color != color;
}

/// A ticket-stub card: a rounded panel with a notch punched in the right edge
/// and a dashed tear line.
class TicketStubCard extends StatelessWidget {
  const TicketStubCard({
    super.key,
    required this.child,
    this.accent = AppColors.gilt,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color accent;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _TicketPainter(accent),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _TicketPainter extends CustomPainter {
  const _TicketPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    const notch = 7.0;
    final body = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, size.height),
          const Radius.circular(12),
        ),
      );
    canvas.drawPath(body, Paint()..color = AppColors.stageInkRaised);
    canvas.drawPath(
      body,
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // The two notches are punched with the page colour so the card reads as a
    // torn ticket even over a gradient.
    final punch = Paint()..color = AppColors.stageInk;
    canvas.drawCircle(Offset(0, size.height / 2), notch, punch);
    canvas.drawCircle(Offset(size.width, size.height / 2), notch, punch);

    // Dashed tear line near the right edge.
    final dash = Paint()
      ..color = accent.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    const x = 40.0;
    var y = 10.0;
    while (y < size.height - 10) {
      canvas.drawLine(
        Offset(size.width - x, y),
        Offset(size.width - x, y + 4),
        dash,
      );
      y += 9;
    }
  }

  @override
  bool shouldRepaint(_TicketPainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// Comedy/tragedy mask glyph for Read vs Rehearse.
class MaskGlyph extends StatelessWidget {
  const MaskGlyph({
    super.key,
    this.size = 22,
    this.smiling = true,
    this.color = AppColors.gilt,
  });

  final double size;
  final bool smiling;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _MaskPainter(smiling: smiling, color: color),
      ),
    );
  }
}

class _MaskPainter extends CustomPainter {
  const _MaskPainter({required this.smiling, required this.color});

  final bool smiling;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
    canvas.drawOval(rect, paint);

    final eyeY = size.height * 0.38;
    final eyeSpread = size.width * 0.17;
    canvas.drawCircle(
      Offset(size.width / 2 - eyeSpread, eyeY),
      1.5,
      Paint()..color = color,
    );
    canvas.drawCircle(
      Offset(size.width / 2 + eyeSpread, eyeY),
      1.5,
      Paint()..color = color,
    );

    final mouth = Path();
    if (smiling) {
      mouth
        ..moveTo(size.width * 0.34, size.height * 0.66)
        ..quadraticBezierTo(
          size.width * 0.5,
          size.height * 0.82,
          size.width * 0.66,
          size.height * 0.66,
        );
    } else {
      mouth
        ..moveTo(size.width * 0.34, size.height * 0.74)
        ..quadraticBezierTo(
          size.width * 0.5,
          size.height * 0.58,
          size.width * 0.66,
          size.height * 0.74,
        );
    }
    canvas.drawPath(mouth, paint);
  }

  @override
  bool shouldRepaint(_MaskPainter oldDelegate) =>
      oldDelegate.smiling != smiling || oldDelegate.color != color;
}

/// The curtain across the top of every screen, pinned to the true top edge of
/// the window — above the status bar's content but below the system chrome
/// (camera bump, dynamic island, notifications).
///
/// It is decoration, so it never pushes content down: screens put it first in a
/// [Stack] and lay their header/body over it. Use this instead of placing a
/// [ScallopedValance] inside a column or a `SafeArea`; one widget, one
/// behaviour, everywhere.
class TopCurtain extends StatelessWidget {
  const TopCurtain({super.key, this.height = 20, this.color});

  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: SafeArea(
          bottom: false,
          child: ScallopedValance(
            height: height,
            color: color ?? AppColors.curtain,
          ),
        ),
      ),
    );
  }
}
