// lib/core/widgets/map/pro_map_markers.dart
//
// Google-Maps-grade marker system for flutter_map + OpenStreetMap.
//
// • ProPinMarker  — teardrop pin, TIP anchored to the exact coordinate
//   (custom Alignment math, see osm_map_styles.dart §4), white casing,
//   gradient head, drop shadow + ground-contact ellipse, halo label
//   beside the head, drop-in entrance, "arrived" check badge.
// • DriverLocationMarker — navigation puck: white-ringed gradient dot,
//   heading arrow (Lucide navigation points NE → −45° correction),
//   translucent heading cone, REAL-meter accuracy halo, breathing
//   pulse when idle.
//
// Both are self-animating StatefulWidgets with stable keys, so map
// rebuilds never restart or duplicate their animations.
//
// ★ IMPORT NOTE: latlong2 exports its own `Path<T>` (a geo-point
//   sequence) which collides with dart:ui's drawing `Path` used by
//   CustomPainter. `hide Path` keeps the canvas Path unambiguous.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path; // ← canvas Path wins

import '../../theme/app_colors.dart';

// ═══════════════════════════════════════════════════════════════════
// TEARDROP PIN
// ═══════════════════════════════════════════════════════════════════

class ProPinMarker extends StatefulWidget {
  final Color color;
  final IconData icon;
  final String? label;
  final bool emphasized; // active navigation target → colored glow
  final bool arrived;    // driver inside the zone → check badge
  final double labelW;
  final double labelH;

  // Fixed geometry — shared with the builder so the anchor math and
  // the painter can never drift apart.
  static const double kRadius = 17;
  static const double kPadSide = 6;
  static const double kPadTop = 6;
  static const double kTail = 13;
  static const double kPadBottom = 7;
  static const double kBoxW = 46;  // 2·(17+6)
  static const double kBoxH = 60;  // 6+34+13+7
  static const double kTipY = 53;  // 6+34+13  → the geographic point
  static const double kHeadCx = 23;
  static const double kHeadCy = 23;
  static const double kLabelGap = 4;

  const ProPinMarker({
    super.key,
    required this.color,
    required this.icon,
    required this.labelW,
    required this.labelH,
    this.label,
    this.emphasized = false,
    this.arrived = false,
  });

  static const TextStyle _labelStyle = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w800,
    color: AppColors.onSurface,
    letterSpacing: 0.1,
    height: 1.15,
  );

  /// Builds a flutter_map Marker whose PIN TIP sits exactly on [point],
  /// even though the halo label extends to the right.
  static Marker build({
    required LatLng point,
    required Color color,
    required IconData icon,
    String? label,
    bool emphasized = false,
    bool arrived = false,
    Key? key,
  }) {
    double labelW = 0;
    double labelH = 0;
    if (label != null && label.trim().isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(text: label, style: _labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 118);
      labelW = tp.width + 4; // halo stroke padding
      labelH = tp.height;
    }

    final w = kBoxW + (labelW > 0 ? kLabelGap + labelW + 2 : 0);
    const h = kBoxH;

    // anchorLeft = w/2·(x+1) = tipX  →  x = 2·tipX/w − 1   (same for y)
    final alignment = Alignment(
      2 * kHeadCx / w - 1,
      2 * kTipY / h - 1,
    );

    return Marker(
      key: key,
      point: point,
      width: w,
      height: h,
      alignment: alignment,
      child: ProPinMarker(
        color: color,
        icon: icon,
        label: label,
        labelW: labelW,
        labelH: labelH,
        emphasized: emphasized,
        arrived: arrived,
      ),
    );
  }

  @override
  State<ProPinMarker> createState() => _ProPinMarkerState();
}

class _ProPinMarkerState extends State<ProPinMarker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..forward();

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = ProPinMarker.kBoxW +
        (widget.labelW > 0
            ? ProPinMarker.kLabelGap + widget.labelW + 2
            : 0);

    return SizedBox(
      width: w,
      height: ProPinMarker.kBoxH,
      child: AnimatedBuilder(
        animation: _entrance,
        builder: (context, child) {
          final v = _entrance.value;
          final drop = Curves.easeOutBack.transform(v);
          final fade = (v * 2).clamp(0.0, 1.0);
          return Opacity(
            opacity: fade,
            child: Transform.translate(
              offset: Offset(0, -18 * (1 - drop)),
              child: child,
            ),
          );
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CustomPaint(
              size: Size(w, ProPinMarker.kBoxH),
              painter: _PinPainter(
                color: widget.color,
                emphasized: widget.emphasized,
              ),
            ),
            // White glyph centered in the head.
            Positioned(
              left: ProPinMarker.kHeadCx - 9,
              top: ProPinMarker.kHeadCy - 9,
              child: Icon(widget.icon, size: 18, color: Colors.white),
            ),
            // "You are inside the zone" badge.
            if (widget.arrived)
              Positioned(
                left: ProPinMarker.kHeadCx + 7,
                top: ProPinMarker.kHeadCy + 7,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppColors.fleetGreen,
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: const Icon(
                    LucideIcons.check,
                    size: 10,
                    color: AppColors.fleetGreen,
                  ),
                ),
              ),
            // Google-style halo label beside the head (white stroke
            // under dark text) — never a floating white pill.
            if (widget.label != null && widget.labelW > 0)
              Positioned(
                left: ProPinMarker.kBoxW + ProPinMarker.kLabelGap,
                top: ProPinMarker.kHeadCy - widget.labelH / 2,
                width: widget.labelW,
                child: Stack(
                  children: [
                    Text(
                      widget.label!,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: ProPinMarker._labelStyle.copyWith(
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 3.4
                          ..strokeJoin = StrokeJoin.round
                          ..color = Colors.white,
                      ),
                    ),
                    Text(
                      widget.label!,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: ProPinMarker._labelStyle,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PinPainter extends CustomPainter {
  final Color color;
  final bool emphasized;
  _PinPainter({required this.color, required this.emphasized});

  Path _pinPath() {
    const r = ProPinMarker.kRadius;
    const cx = ProPinMarker.kHeadCx;
    const cy = ProPinMarker.kHeadCy;
    const tipY = ProPinMarker.kTipY;
    const tail = ProPinMarker.kTail;

    // Head arc runs 130° → 410°(=50°): ~280° of circle, tail takes
    // the bottom 80° — the classic Google balloon silhouette.
    // The arc ENDS at the right attach point (50°) implicitly, so
    // only the left attach point needs to be computed.
    final aL = Offset(
      cx + r * math.cos(130 * math.pi / 180),
      cy + r * math.sin(130 * math.pi / 180),
    );

    final path = Path()
      ..moveTo(cx, tipY)
      ..cubicTo(
        cx - r * 0.16, tipY - tail * 0.35,
        cx - r * 0.72, cy + r * 0.92,
        aL.dx, aL.dy,
      )
      ..addArc(
        Rect.fromCircle(center: const Offset(cx, cy), radius: r),
        130 * math.pi / 180,
        280 * math.pi / 180,
      )
      ..cubicTo(
        cx + r * 0.72, cy + r * 0.92,
        cx + r * 0.16, tipY - tail * 0.35,
        cx, tipY,
      )
      ..close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _pinPath();

    // Elevation shadow (colored glow for the active target).
    canvas.drawShadow(
      path,
      emphasized
          ? color.withValues(alpha: 0.55)
          : const Color(0x88000000),
      emphasized ? 7 : 4,
      false,
    );

    // Ground-contact ellipse — the pin stands ON the map.
    canvas.drawOval(
      Rect.fromCenter(
        center: const Offset(
          ProPinMarker.kHeadCx,
          ProPinMarker.kTipY + 2.5,
        ),
        width: 15,
        height: 5,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );

    // Gradient body: lighter crown → base → slightly deeper tail.
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(color, Colors.white, 0.22)!,
            color,
            Color.lerp(color, Colors.black, 0.14)!,
          ],
        ).createShader(
          const Rect.fromLTWH(0, 0, ProPinMarker.kBoxW, ProPinMarker.kTipY),
        ),
    );

    // White casing — the contrast trick that works on pastel OSM.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );

    // Subtle crown highlight for depth.
    canvas.drawArc(
      Rect.fromCircle(
        center: const Offset(
          ProPinMarker.kHeadCx,
          ProPinMarker.kHeadCy,
        ),
        radius: ProPinMarker.kRadius - 4,
      ),
      -2.4,
      1.6,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _PinPainter old) =>
      old.color != color || old.emphasized != emphasized;
}

// ═══════════════════════════════════════════════════════════════════
// DRIVER LOCATION PUCK
// ═══════════════════════════════════════════════════════════════════

class DriverLocationMarker extends StatefulWidget {
  final double? headingDeg; // null / invalid → car glyph, no cone
  final bool navigating;
  final double accuracyRadiusPx;
  final bool pulse;
  final Color color;

  static const double _coneRadius = 46;

  const DriverLocationMarker({
    super.key,
    required this.navigating,
    required this.accuracyRadiusPx,
    this.headingDeg,
    this.pulse = true,
    this.color = AppColors.fleetGreen,
  });

  static double boxSize(double accuracyRadiusPx) =>
      2 * (math.max(accuracyRadiusPx, _coneRadius) + 6);

  /// Centered marker (the puck's center IS the coordinate).
  static Marker build({
    required LatLng point,
    required bool navigating,
    double? headingDeg,
    double accuracyRadiusPx = 30,
    bool pulse = true,
    Color color = AppColors.fleetGreen,
    Key? key,
  }) {
    final box = boxSize(accuracyRadiusPx);
    return Marker(
      key: key,
      point: point,
      width: box,
      height: box,
      child: DriverLocationMarker(
        navigating: navigating,
        headingDeg: headingDeg,
        accuracyRadiusPx: accuracyRadiusPx,
        pulse: pulse,
        color: color,
      ),
    );
  }

  @override
  State<DriverLocationMarker> createState() => _DriverLocationMarkerState();
}

class _DriverLocationMarkerState extends State<DriverLocationMarker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _pulse.repeat();
  }

  @override
  void didUpdateWidget(covariant DriverLocationMarker old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!widget.pulse && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = DriverLocationMarker.boxSize(widget.accuracyRadiusPx);
    final acc = widget.accuracyRadiusPx;
    final puck = widget.navigating ? 44.0 : 40.0;
    final heading = widget.headingDeg;
    final hasHeading = heading != null && heading.isFinite && heading >= 0;

    return SizedBox(
      width: box,
      height: box,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 1) REAL-meter GPS accuracy halo (Google's blue circle,
          //    in brand green). Size comes from the camera zoom.
          Container(
            width: acc * 2,
            height: acc * 2,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.09),
              border: Border.all(
                color: widget.color.withValues(alpha: 0.22),
                width: 1,
              ),
            ),
          ),

          // 2) Heading cone — where the driver is facing.
          if (hasHeading)
            Transform.rotate(
              angle: heading * math.pi / 180,
              child: CustomPaint(
                size: Size(
                  DriverLocationMarker._coneRadius * 2,
                  DriverLocationMarker._coneRadius * 2,
                ),
                painter: _ConePainter(widget.color),
              ),
            ),

          // 3) Breathing pulse (idle only — nav mode uses the cone).
          if (widget.pulse)
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final v = _pulse.value;
                return Transform.scale(
                  scale: 1 + 0.55 * v,
                  child: Opacity(
                    opacity: 0.30 * (1 - v),
                    child: child,
                  ),
                );
              },
              child: Container(
                width: puck,
                height: puck,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ),

          // 4) The puck itself: white ring, gradient body, arrow.
          Container(
            width: puck,
            height: puck,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(widget.color, Colors.white, 0.18)!,
                  widget.color,
                  Color.lerp(widget.color, Colors.black, 0.10)!,
                ],
              ),
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
                BoxShadow(
                  color: widget.color.withValues(alpha: 0.35),
                  blurRadius: 12,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Center(
              child: hasHeading
                  ? Transform.rotate(
                      // Lucide "navigation" points NE (45°) → −45°.
                      angle: (heading - 45) * math.pi / 180,
                      child: Icon(
                        LucideIcons.navigation,
                        size: widget.navigating ? 20 : 18,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      LucideIcons.car,
                      size: 17,
                      color: Colors.white,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConePainter extends CustomPainter {
  final Color color;
  _ConePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    const half = 26 * math.pi / 180;

    final path = Path()
      ..moveTo(c.dx, c.dy)
      ..arcTo(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2 - half,
        half * 2,
        false,
      )
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.38),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.15, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _ConePainter old) => old.color != color;
}