// lib/core/widgets/map/osm_map_styles.dart
//
// ═══════════════════════════════════════════════════════════════════
// OPENSTREETMAP — RESEARCH NOTES (why the markers are built this way)
// ═══════════════════════════════════════════════════════════════════
//
// 1. TILE MODEL
//    OSM raster tiles are 256×256 px in Web Mercator (EPSG:3857),
//    addressed z/x/y. At zoom z the world is 256·2^z px wide.
//    Meters-per-pixel at latitude φ:
//        mpp = 40_075_016.686 · cos(φ) / (256 · 2^z)
//    → used below to size the GPS-accuracy halo in REAL meters,
//      exactly like Google's blue accuracy circle.
//
// 2. TILE USAGE POLICY (tile.openstreetmap.org)
//    • A valid identifying User-Agent / package name is REQUIRED
//      (flutter_map: userAgentPackageName).
//    • Attribution "© OpenStreetMap contributors" MUST be visible
//      and link to openstreetmap.org/copyright → OsmAttributionChip.
//    • maxNativeZoom = 19 (standard + HOT). No bulk prefetching.
//    • Two official-family styles are offered, both OSM data:
//      – Standard "Carto" (pastel pink residential, white roads)
//      – Humanitarian (HOT) — roads emphasized, ideal for driving.
//
// 3. WHY THE OLD MARKERS LOOKED WRONG ON OSM
//    OSM Carto is a LOW-CONTRAST pastel basemap (pink blocks, pale
//    roads). Google solves this with:
//      a) TEARDROP PINS whose TIP is the exact coordinate — not a
//         floating pill with a decorative stem.
//      b) A white casing + soft drop shadow + ground-contact ellipse
//         so the pin reads as an object standing ON the map.
//      c) Labels as HALO TEXT beside the pin (white stroke around
//         dark text), never inside a big white bubble.
//      d) The user position as a PUCK: white-ringed dot + heading
//         arrow + translucent direction cone + accuracy halo.
//
// 4. FLUTTER_MAP ANCHORING (v6+ / v8 semantics — verified)
//    Marker.alignment describes where the marker sits RELATIVE to
//    the point: anchorLeft = w/2·(x+1), anchorTop = h/2·(y+1), and
//    the widget is placed at (px − (w − anchorLeft), py − (h − anchorTop)).
//    → Alignment.topCenter puts the widget's BOTTOM on the point.
//    → For a pin whose tip is NOT at the widget's bottom-center
//      (label extends right, ground shadow below tip) we compute a
//      custom Alignment so the TIP lands on the coordinate to the
//      pixel:  x = 2·tipX/w − 1,  y = 2·tipY/h − 1.
//
// 5. ROUTE RENDERING
//    Google/Citymapper-style casing: soft shadow → white casing →
//    saturated core, round caps/joins. Reads cleanly on pastel OSM.
// ═══════════════════════════════════════════════════════════════════

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_typography.dart';
import '../custom_button.dart';

/// Meters per pixel at [lat] and [zoom] on 256px Web-Mercator tiles.
double metersPerPixel(double lat, double zoom) {
  final cosLat = math.cos(lat * math.pi / 180.0).abs().clamp(0.01, 1.0);
  return 40075016.686 * cosLat / (256.0 * math.pow(2.0, zoom));
}

/// Official OSM-family raster styles. Both keep OpenStreetMap data.
enum OsmMapStyle { standard, humanitarian }

extension OsmMapStyleX on OsmMapStyle {
  String get prefValue => name;

  static OsmMapStyle fromPref(String? v) =>
      v == 'humanitarian' ? OsmMapStyle.humanitarian : OsmMapStyle.standard;

  String get urlTemplate => switch (this) {
        OsmMapStyle.standard =>
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        OsmMapStyle.humanitarian =>
          'https://{s}.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png',
      };

  List<String> get subdomains => switch (this) {
        OsmMapStyle.standard => const <String>[],
        OsmMapStyle.humanitarian => const ['a', 'b', 'c'],
      };

  String displayName(String lang) => switch (this) {
        OsmMapStyle.standard => MapL10n.pick(lang, 'Standard', 'Standard'),
        OsmMapStyle.humanitarian =>
          MapL10n.pick(lang, 'Roads & Routes', 'Routes & axes'),
      };

  String displayDesc(String lang) => switch (this) {
        OsmMapStyle.standard => MapL10n.pick(
            lang,
            'Classic OpenStreetMap view',
            'Vue OpenStreetMap classique',
          ),
        OsmMapStyle.humanitarian => MapL10n.pick(
            lang,
            'Humanitarian style — roads emphasized',
            'Style humanitaire — routes mises en avant',
          ),
      };
}

/// Builds a policy-compliant OSM TileLayer (identifying UA, native
/// zoom cap, error reporting).
TileLayer buildOsmTileLayer(
  OsmMapStyle style, {
  void Function(TileImage, Object, StackTrace?)? errorTileCallback,
}) {
  return TileLayer(
    urlTemplate: style.urlTemplate,
    subdomains: style.subdomains,
    userAgentPackageName: 'com.transitoo.driver',
    maxNativeZoom: 19,
    errorTileCallback: errorTileCallback,
  );
}

/// Tiny EN/FR helper for the map chrome only — the rest of the app
/// keeps using AppLocalizations.
class MapL10n {
  MapL10n._();
  static String pick(String lang, String en, String fr) =>
      lang == 'fr' ? fr : en;

  static String layersTitle(String lang) =>
      pick(lang, 'Map layers', 'Couches de carte');
  static String zoneTitle(String lang) =>
      pick(lang, 'Arrival zone', 'Zone d\'arrivée');
  static String zoneHint(String lang) => pick(
        lang,
        'Show the 150 m confirmation circle',
        'Afficher le cercle de confirmation de 150 m',
      );
  static String done(String lang) => pick(lang, 'Done', 'Terminé');
}

/// Visible, tappable OSM attribution — required by the tile policy.
class OsmAttributionChip extends StatelessWidget {
  const OsmAttributionChip({super.key});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        try {
          await launchUrl(
            Uri.parse('https://www.openstreetmap.org/copyright'),
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {}
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        
      ),
    );
  }
}

/// Bottom sheet: live map-style switch + arrival-zone toggle.
/// Applies immediately through callbacks; the caller persists.
class MapLayersSheet extends StatefulWidget {
  final OsmMapStyle current;
  final bool showArrivalZone;
  final ValueChanged<OsmMapStyle> onStyleChanged;
  final ValueChanged<bool> onZoneChanged;

  const MapLayersSheet({
    super.key,
    required this.current,
    required this.showArrivalZone,
    required this.onStyleChanged,
    required this.onZoneChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required OsmMapStyle current,
    required bool showArrivalZone,
    required ValueChanged<OsmMapStyle> onStyleChanged,
    required ValueChanged<bool> onZoneChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => MapLayersSheet(
        current: current,
        showArrivalZone: showArrivalZone,
        onStyleChanged: onStyleChanged,
        onZoneChanged: onZoneChanged,
      ),
    );
  }

  @override
  State<MapLayersSheet> createState() => _MapLayersSheetState();
}

class _MapLayersSheetState extends State<MapLayersSheet> {
  late OsmMapStyle _style = widget.current;
  late bool _zone = widget.showArrivalZone;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              MapL10n.layersTitle(lang),
              style: AppTypography.headlineSm.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            for (final s in OsmMapStyle.values) ...[
              _StyleCard(
                style: s,
                lang: lang,
                selected: _style == s,
                onTap: () {
                  setState(() => _style = s);
                  widget.onStyleChanged(s); // live apply
                },
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.navOrange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.crosshair,
                      size: 18,
                      color: AppColors.navOrange,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MapL10n.zoneTitle(lang),
                          style: AppTypography.labelLg.copyWith(fontSize: 14),
                        ),
                        Text(
                          MapL10n.zoneHint(lang),
                          style: AppTypography.bodyXs.copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _zone,
                    activeColor: AppColors.fleetGreen,
                    onChanged: (v) {
                      setState(() => _zone = v);
                      widget.onZoneChanged(v); // live apply
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            CustomButton(
              text: MapL10n.done(lang),
              height: 48,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleCard extends StatelessWidget {
  final OsmMapStyle style;
  final String lang;
  final bool selected;
  final VoidCallback onTap;

  const _StyleCard({
    required this.style,
    required this.lang,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.fleetGreen.withValues(alpha: 0.06)
              : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? AppColors.fleetGreen
                : AppColors.outlineVariant.withValues(alpha: 0.6),
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CustomPaint(
                size: const Size(92, 62),
                painter: _StylePreviewPainter(style),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    style.displayName(lang),
                    style: AppTypography.labelLg.copyWith(
                      fontSize: 14,
                      fontWeight:
                          selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    style.displayDesc(lang),
                    style: AppTypography.bodyXs.copyWith(fontSize: 11),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppColors.fleetGreen : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? AppColors.fleetGreen
                      : AppColors.outlineVariant,
                  width: 2,
                ),
              ),
              child: selected
                  ? const Icon(LucideIcons.check,
                      size: 13, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Hand-drawn miniature of each tile palette (buildings, park,
/// roads) so the choice is instantly legible.
class _StylePreviewPainter extends CustomPainter {
  final OsmMapStyle style;
  _StylePreviewPainter(this.style);

  @override
  void paint(Canvas canvas, Size size) {
    final hot = style == OsmMapStyle.humanitarian;
    final bg = hot ? const Color(0xFFF7F3EC) : const Color(0xFFF5E9E5);
    final building =
        hot ? const Color(0xFFEDE6DA) : const Color(0xFFE9DFDA);
    final park = hot ? const Color(0xFFD4EAC8) : const Color(0xFFCDE8C5);
    final minorCasing =
        hot ? const Color(0xFFD8CFC0) : const Color(0xFFE0D6D0);
    final mainFill = hot ? const Color(0xFFEF9A6A) : const Color(0xFFFCE9A6);
    final mainCasing =
        hot ? const Color(0xFFC96F3F) : const Color(0xFFE8C97A);

    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    final b = Paint()..color = building;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(6, 6, 26, 18), const Radius.circular(2)),
        b);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(58, 8, 28, 14), const Radius.circular(2)),
        b);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(10, 40, 24, 16), const Radius.circular(2)),
        b);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(62, 42, 22, 14), const Radius.circular(2)),
        b);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(40, 26, 14, 10), const Radius.circular(3)),
        Paint()..color = park);

    void road(Path p, double w, Color casing, Color fill) {
      canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w + 2
            ..strokeCap = StrokeCap.round
            ..color = casing);
      canvas.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round
            ..color = fill);
    }

    final minor = Path()
      ..moveTo(0, 32)
      ..lineTo(size.width, 30);
    road(minor, 3, minorCasing, Colors.white);

    final main = Path()
      ..moveTo(44, 0)
      ..cubicTo(46, 22, 40, 40, 48, size.height);
    road(main, hot ? 5.5 : 4.5, mainCasing, mainFill);
  }

  @override
  bool shouldRepaint(covariant _StylePreviewPainter old) =>
      old.style != style;
}