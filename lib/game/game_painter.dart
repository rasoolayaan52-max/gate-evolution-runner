import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

enum GamePhase { home, running, clash, win, lose }

class GateRow {
  final int index;
  final double worldZ; // starts > 1.0, scrolls toward 1.0 (player/exit)
  final bool greenOnLeft;
  bool passed = false;
  bool choseGood = false;

  GateRow({
    required this.index,
    required this.worldZ,
    required this.greenOnLeft,
  });
}

class DustPuff {
  double x, y, vx, vy, r, life, maxLife;
  Color color;
  DustPuff({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.r,
    required this.maxLife,
    required this.color,
  }) : life = 0;
}

class ImpactStar {
  double x, y, rot, vRot, size, life, maxLife;
  Color color;
  ImpactStar({
    required this.x,
    required this.y,
    required this.rot,
    required this.vRot,
    required this.size,
    required this.maxLife,
    required this.color,
  }) : life = 0;
}

class ConfettiPiece {
  double x, y, vx, vy, w, h, rot, vRot;
  Color color;
  ConfettiPiece({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.w,
    required this.h,
    required this.rot,
    required this.vRot,
    required this.color,
  });
}

class BurstParticle {
  double x, y, vx, vy, r, life, maxLife;
  Color color;
  BurstParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.r,
    required this.maxLife,
    required this.color,
  }) : life = 0;
}

class GameRenderSnapshot {
  final GamePhase phase;
  final double scrollDist;
  final double runTime;
  final double laneLerp; // 0.0 = left lane (28%), 1.0 = right lane (72%)
  final double laneTilt;
  final int stage;
  final double evoPop;
  final double flashAlpha;
  final Color flashColor;
  final double shakeX;
  final double shakeY;
  final double bossApproach; // 0.0 resting top .. 1.0 arrived at clash
  final double clashTimer;
  final Color greenGateColor;
  final Color redGateColor;
  final List<GateRow> gates;
  final List<ui.Image> heroStages;
  final ui.Image? bossImage;
  final ui.Image? goodItemImage;
  final ui.Image? badItemImage;
  final List<DustPuff> dustPuffs;
  final List<ImpactStar> impactStars;
  final List<BurstParticle> particles;
  final List<ConfettiPiece> confetti;

  const GameRenderSnapshot({
    required this.phase,
    required this.scrollDist,
    required this.runTime,
    required this.laneLerp,
    required this.laneTilt,
    required this.stage,
    required this.evoPop,
    required this.flashAlpha,
    required this.flashColor,
    required this.shakeX,
    required this.shakeY,
    required this.bossApproach,
    required this.clashTimer,
    required this.greenGateColor,
    required this.redGateColor,
    required this.gates,
    required this.heroStages,
    required this.bossImage,
    required this.goodItemImage,
    required this.badItemImage,
    required this.dustPuffs,
    required this.impactStars,
    required this.particles,
    required this.confetti,
  });
}

/// Strictly minimalist studio-grey perspective runner renderer matching the
/// exact geometry, proportions, borders, and flat crisp gate walls specified.
class GateRunnerPainter extends CustomPainter {
  final GameRenderSnapshot snap;

  // Perspective depth bounds:
  // worldZ = 5.0 -> top vanishing edge (y=38%, width=20%)
  // worldZ = 1.0 -> border exit line  (y=74%, width=100%)
  static const double zFar = 5.0;
  static const double zNear = 1.0;

  static const double yTopFrac = 0.38;
  static const double yExitFrac = 0.74;
  static const double topWidthFrac = 0.20;

  GateRunnerPainter(this.snap);

  /// Maps normalized perspective progress `u` (0 at top vanishing edge,
  /// 1 at y=74% border exit) into screen Y.
  double _yForU(double u, double h) {
    final yTop = h * yTopFrac;
    final yExit = h * yExitFrac;
    return yTop + (yExit - yTop) * u;
  }

  /// Maps `u` (0..1) to road outer width in pixels.
  double _roadWidthForU(double u, double w) {
    final topW = w * topWidthFrac;
    return topW + (w - topW) * u;
  }

  /// Maps `u` (0..1) to racing-curb border thickness (2.5px top -> 6.0px exit).
  double _borderThicknessForU(double u) {
    return 2.5 + (6.0 - 2.5) * u.clamp(0.0, 1.0);
  }

  /// True 1/z perspective mapping from relative depth `relZ` (5.0 far .. 1.0 near)
  /// to linear screen fraction `u` (0.0 far .. 1.0 near).
  double _uFromRelZ(double relZ) {
    if (relZ <= 0.05) return 2.8;
    final inv = 1.0 / relZ;
    return (inv - (1.0 / zFar)) / ((1.0 / zNear) - (1.0 / zFar));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.save();
    if (snap.shakeX != 0 || snap.shakeY != 0) {
      canvas.translate(snap.shakeX, snap.shakeY);
    }

    _drawStudioBackground(canvas, w, h);
    _drawPerspectiveRoad(canvas, w, h);
    _drawRoadBorders(canvas, w, h);
    _drawCenterLaneDashes(canvas, w, h);

    // Track Boss standing at the top vanishing edge (growing only during approach)
    _drawTrackBoss(canvas, w, h);

    // 5 Gate Walls sorted back-to-front by depth
    if (snap.phase == GamePhase.running || snap.phase == GamePhase.clash) {
      final sorted = List<GateRow>.from(snap.gates)
        ..sort((a, b) => b.worldZ.compareTo(a.worldZ));
      for (final gate in sorted) {
        _drawGateWall(canvas, w, h, gate);
      }
    }

    // Track Player sprite in foreground
    _drawTrackPlayer(canvas, w, h);

    // Lightweight effects
    _drawParticles(canvas);
    _drawClashEffects(canvas);
    _drawConfetti(canvas);

    // Subtle green / red screen tint flash on gate pass
    if (snap.flashAlpha > 0.005) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = snap.flashColor.withValues(alpha: snap.flashAlpha),
      );
    }

    canvas.restore();
  }

  void _drawStudioBackground(Canvas canvas, double w, double h) {
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, h),
        const [
          Color(0xFFA6A19C),
          Color(0xFFB0ACA7),
        ],
      );
    canvas.drawRect(Offset(0, 0) & Size(w, h), paint);
  }

  void _drawPerspectiveRoad(Canvas canvas, double w, double h) {
    final yTop = h * yTopFrac;
    final yExit = h * yExitFrac;
    final topHalf = w * topWidthFrac * 0.5;
    final cx = w * 0.5;

    final path = Path()
      ..moveTo(cx - topHalf, yTop)
      ..lineTo(cx + topHalf, yTop)
      ..lineTo(w, yExit)
      ..lineTo(w, h + 10)
      ..lineTo(0, h + 10)
      ..lineTo(0, yExit)
      ..close();

    canvas.drawPath(
      path,
      Paint()..color = const Color(0xFFB5B5B5),
    );
  }

  void _drawRoadBorders(Canvas canvas, double w, double h) {
    final cx = w * 0.5;
    const stepZ = 0.20;
    final phaseOffset = (snap.scrollDist * 0.95) % (stepZ * 2);

    // Generate clean alternating red/white curb segments from u = 0 to u = 1
    // in perspective depth so stripes foreshorten naturally and never flip color.
    final redPaint = Paint()..color = const Color(0xFFE53935);
    final whitePaint = Paint()..color = const Color(0xFFFFFFFF);

    for (double zBase = zFar + stepZ * 3; zBase > zNear - stepZ * 2; zBase -= stepZ) {
      final z0 = zBase - phaseOffset;
      final z1 = z0 - stepZ;

      final u0 = _uFromRelZ(z0).clamp(0.0, 1.0);
      final u1 = _uFromRelZ(z1).clamp(0.0, 1.0);
      if (u1 <= u0 + 0.001) continue;

      final y0 = _yForU(u0, h);
      final y1 = _yForU(u1, h);

      final half0 = _roadWidthForU(u0, w) * 0.5;
      final half1 = _roadWidthForU(u1, w) * 0.5;

      final t0 = _borderThicknessForU(u0);
      final t1 = _borderThicknessForU(u1);

      final stripeIndex = ((zBase / stepZ).round()).abs();
      final paint = stripeIndex.isEven ? redPaint : whitePaint;

      // Left angled curb hugging outside-to-edge of road
      final leftPoly = Path()
        ..moveTo(cx - half0, y0)
        ..lineTo(cx - half0 + t0, y0)
        ..lineTo(cx - half1 + t1, y1)
        ..lineTo(cx - half1, y1)
        ..close();
      canvas.drawPath(leftPoly, paint);

      // Right angled curb
      final rightPoly = Path()
        ..moveTo(cx + half0 - t0, y0)
        ..lineTo(cx + half0, y0)
        ..lineTo(cx + half1, y1)
        ..lineTo(cx + half1 - t1, y1)
        ..close();
      canvas.drawPath(rightPoly, paint);
    }
  }

  void _drawCenterLaneDashes(Canvas canvas, double w, double h) {
    final cx = w * 0.5;
    final yTop = h * yTopFrac;
    final dashPaint = Paint()..color = const Color(0xFFFFFFFF);

    // Scroll continuously in perspective depth space from zFar down past foreground.
    const period = 0.58;
    const duty = 0.50;
    final scrollMod = (snap.scrollDist * 1.15) % period;

    // Upper trapezoid (u: 0..1)
    for (double z = zFar + period; z > 0.45; z -= period) {
      final zFarEdge = z - scrollMod;
      final zNearEdge = zFarEdge - period * duty;

      final u0 = _uFromRelZ(zFarEdge);
      final u1 = _uFromRelZ(zNearEdge);
      if (u1 <= 0.0) continue;

      final cu0 = u0.clamp(0.0, 1.8);
      final cu1 = u1.clamp(0.0, 1.9);
      if (cu1 <= cu0 + 0.004) continue;

      final y0 = _yForU(cu0, h);
      final y1 = _yForU(cu1, h);
      if (y1 < yTop || y0 > h + 20) continue;

      // Width scales cleanly: ~2px near top -> ~7px in foreground
      final halfW0 = (2.0 + 5.0 * cu0.clamp(0.0, 1.0)) * 0.5;
      final halfW1 = (2.0 + 5.0 * cu1.clamp(0.0, 1.0)) * 0.5;

      // Clamp foreground dash bar length comfortably around ~60px
      final clampedY1 = (cu1 > 1.0) ? math.min(y1, y0 + 62.0) : y1;

      final poly = Path()
        ..moveTo(cx - halfW0, math.max(yTop, y0))
        ..lineTo(cx + halfW0, math.max(yTop, y0))
        ..lineTo(cx + halfW1, math.min(h + 20, clampedY1))
        ..lineTo(cx - halfW1, math.min(h + 20, clampedY1))
        ..close();
      canvas.drawPath(poly, dashPaint);
    }
  }

  void _drawGateWall(Canvas canvas, double w, double h, GateRow gate) {
    if (gate.passed) return;
    final relZ = gate.worldZ - snap.scrollDist;
    if (relZ > zFar + 0.05 || relZ < 0.72) return;

    final u = _uFromRelZ(relZ);
    if (u < 0.0 || u > 1.25) return;

    final cx = w * 0.5;
    final yBottom = _yForU(u, h);
    final outerW = _roadWidthForU(u.clamp(0.0, 1.0), w);
    final borderT = _borderThicknessForU(u.clamp(0.0, 1.0));

    // Exact width between inner edges of left & right road borders
    final wallW = math.max(12.0, outerW - borderT * 2.0);
    // Exact wall height: 16% of combined two-lane width at this depth
    final wallH = wallW * 0.16;
    final wallTop = yBottom - wallH;
    final halfW = wallW * 0.5;

    final leftColor =
        gate.greenOnLeft ? snap.greenGateColor : snap.redGateColor;
    final rightColor =
        gate.greenOnLeft ? snap.redGateColor : snap.greenGateColor;

    // Flat, opaque left half & right half (NO arches, NO pillars, NO shadows, NO text)
    canvas.drawRect(
      Rect.fromLTWH(cx - halfW, wallTop, halfW, wallH),
      Paint()..color = leftColor,
    );
    canvas.drawRect(
      Rect.fromLTWH(cx, wallTop, halfW, wallH),
      Paint()..color = rightColor,
    );

    // Crisp 2.5px white vertical seam down center (50/50 split)
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(cx, wallTop + wallH * 0.5),
        width: 2.5,
        height: wallH,
      ),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    // Gate icons: size = 1.2x wall height, bottom ~35% overlapping wall, top ~65% above
    final iconSize = wallH * 1.2;
    final iconBottom = wallTop + iconSize * 0.35;
    final iconTop = iconBottom - iconSize;

    final leftImg = gate.greenOnLeft ? snap.goodItemImage : snap.badItemImage;
    final rightImg = gate.greenOnLeft ? snap.badItemImage : snap.goodItemImage;

    if (leftImg != null) {
      _drawFittedImage(
        canvas,
        leftImg,
        Rect.fromLTWH(
          cx - halfW * 0.5 - iconSize * 0.5,
          iconTop,
          iconSize,
          iconSize,
        ),
      );
    }
    if (rightImg != null) {
      _drawFittedImage(
        canvas,
        rightImg,
        Rect.fromLTWH(
          cx + halfW * 0.5 - iconSize * 0.5,
          iconTop,
          iconSize,
          iconSize,
        ),
      );
    }
  }

  void _drawTrackBoss(Canvas canvas, double w, double h) {
    final boss = snap.bossImage;
    if (boss == null) return;
    if (snap.phase == GamePhase.win) return;

    final cx = w * 0.5;
    // Standing tiny at top of road (y=35%..43% -> ~8% of screen height)
    final baseH = h * 0.08;
    final baseFeetY = h * 0.43;

    // Grow larger only during final approach after Gate 5
    final approach = snap.bossApproach.clamp(0.0, 1.0);
    final bossH = baseH + (h * 0.27 - baseH) * approach;
    var feetY = baseFeetY + (h * 0.77 - baseFeetY) * approach;
    var drawX = cx;

    if (snap.phase == GamePhase.clash) {
      drawX += math.sin(snap.clashTimer * 38.0) * 18.0;
      feetY += math.cos(snap.clashTimer * 28.0) * 7.0;
    }

    final bossW = bossH;
    final dst = Rect.fromLTWH(drawX - bossW * 0.5, feetY - bossH, bossW, bossH);
    _drawFittedImage(canvas, boss, dst);
  }

  void _drawTrackPlayer(Canvas canvas, double w, double h) {
    if (snap.heroStages.isEmpty) return;
    if (snap.phase == GamePhase.lose) return;

    final stageIdx = snap.stage.clamp(0, snap.heroStages.length - 1);
    final hero = snap.heroStages[stageIdx];

    // Smoothly slide between Left Lane (x=28%) and Right Lane (x=72%)
    var x = w * (0.28 + (0.72 - 0.28) * snap.laneLerp);
    var feetY = h * 0.82;
    final popScale = 1.0 + math.sin(snap.evoPop * math.pi) * 0.16;
    final spriteH = h * 0.25 * popScale;
    final spriteW = spriteH;

    final isRunning =
        snap.phase == GamePhase.running || snap.phase == GamePhase.home;
    final runBob = isRunning ? (math.sin(snap.runTime * 11.5).abs() * 7.0) : 0.0;
    final winHop =
        snap.phase == GamePhase.win ? (math.sin(snap.runTime * 6.5).abs() * 18.0) : 0.0;

    if (snap.phase == GamePhase.clash) {
      x = w * 0.5 + math.sin(snap.clashTimer * 40.0 + 1.5) * 18.0;
      feetY = h * 0.78 + math.sin(snap.clashTimer * 26.0) * 7.0;
    }

    canvas.save();
    canvas.translate(x, feetY - runBob - winHop);
    canvas.rotate(snap.laneTilt);
    _drawFittedImage(
      canvas,
      hero,
      Rect.fromLTWH(-spriteW * 0.5, -spriteH, spriteW, spriteH),
    );
    canvas.restore();
  }

  void _drawParticles(Canvas canvas) {
    for (final p in snap.particles) {
      final a = (1.0 - p.life / p.maxLife).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(p.x, p.y),
        p.r,
        Paint()..color = p.color.withValues(alpha: a),
      );
    }
  }

  void _drawClashEffects(Canvas canvas) {
    for (final d in snap.dustPuffs) {
      final a = (1.0 - d.life / d.maxLife).clamp(0.0, 1.0) * 0.92;
      canvas.drawCircle(
        Offset(d.x, d.y),
        d.r,
        Paint()..color = d.color.withValues(alpha: a),
      );
      canvas.drawCircle(
        Offset(d.x, d.y),
        d.r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF94A3B8).withValues(alpha: a * 0.5),
      );
    }

    for (final st in snap.impactStars) {
      final t = (st.life / st.maxLife).clamp(0.0, 1.0);
      final a = (1.0 - t).clamp(0.0, 1.0);
      final sc = 0.7 + math.sin(t * math.pi) * 0.65;
      canvas.save();
      canvas.translate(st.x, st.y);
      canvas.rotate(st.rot);
      canvas.scale(sc);
      final path = _starPath(5, st.size, st.size * 0.44);
      canvas.drawPath(path, Paint()..color = st.color.withValues(alpha: a));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = const Color(0xFF0F172A).withValues(alpha: a),
      );
      canvas.restore();
    }
  }

  void _drawConfetti(Canvas canvas) {
    if (snap.phase != GamePhase.win) return;
    for (final cf in snap.confetti) {
      canvas.save();
      canvas.translate(cf.x, cf.y);
      canvas.rotate(cf.rot);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: cf.w, height: cf.h),
        Paint()..color = cf.color,
      );
      canvas.restore();
    }
  }

  Path _starPath(int spikes, double outerR, double innerR) {
    final path = Path();
    for (var i = 0; i < spikes * 2; i++) {
      final ang = -math.pi * 0.5 + (i * math.pi / spikes);
      final r = i.isEven ? outerR : innerR;
      final pt = Offset(math.cos(ang) * r, math.sin(ang) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  void _drawFittedImage(Canvas canvas, ui.Image image, Rect dst) {
    final srcW = image.width.toDouble();
    final srcH = image.height.toDouble();
    if (srcW <= 0 || srcH <= 0) return;
    final src = Offset.zero & Size(srcW, srcH);

    // Aspect-fit preserving transparent sprite proportions cleanly
    final scale = math.min(dst.width / srcW, dst.height / srcH);
    final fw = srcW * scale;
    final fh = srcH * scale;
    final fitted = Rect.fromLTWH(
      dst.left + (dst.width - fw) * 0.5,
      dst.top + (dst.height - fh),
      fw,
      fh,
    );
    canvas.drawImageRect(
      image,
      src,
      fitted,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(covariant GateRunnerPainter oldDelegate) => true;
}
