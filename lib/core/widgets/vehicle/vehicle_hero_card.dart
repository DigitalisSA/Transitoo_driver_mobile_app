// lib/core/widgets/vehicle/vehicle_hero_card.dart
// Premium hero card: photo, gradient overlay, brand/model, year, reg, status.
// Uses authenticated image loading with Bearer headers. FULLY LOCALIZED.
import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/models/vehicle_model.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import 'package:http/http.dart' as http;

class VehicleHeroCard extends StatelessWidget {
  final VehicleModel vehicle;
  const VehicleHeroCard({super.key, required this.vehicle});

  String get _imageUrl {
    final url = vehicle.heroImageUrl;
    if (url.isEmpty) return '';
    if (url.startsWith('http')) return url;
    final filename = url.split('/').last;
    return '${ApiConstants.vehiclebaseUrl}/api/vehicules/photos/$filename';
  }

  /// Localized status badge. Raw backend values (ACTIVE / INACTIVE)
  /// are translated for display only.
  String _statusLabel(AppLocalizations l10n) {
    final s = (vehicle.statut ?? '').trim().toUpperCase();
    if (s.isEmpty) return l10n.unknownStatus;
    if (s == 'ACTIVE') return l10n.active.toUpperCase();
    if (s == 'INACTIVE') return l10n.inactive.toUpperCase();
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      height: 280,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: AppColors.surfaceContainerLow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ── Background image (authenticated) ──
          if (_imageUrl.isNotEmpty)
            _AuthenticatedHeroImage(imageUrl: _imageUrl)
          else
            _buildPlaceholder(l10n),

          // ── Gradient overlay ──
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withOpacity(0.1),
                  Colors.black.withOpacity(0.6),
                ],
              ),
            ),
          ),

          // ── Content ──
          Positioned(
            left: 20,
            right: 20,
            bottom: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Status badge
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: vehicle.isActive
                        ? AppColors.fleetGreen
                        : AppColors.navOrange,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _statusLabel(l10n),
                    style: AppTypography.labelMd.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 10,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Brand & Model
                Text(
                  vehicle.displayName.isNotEmpty
                      ? vehicle.displayName
                      : l10n.vehicleFallback,
                  style: AppTypography.headlineLg.copyWith(
                    color: Colors.white,
                    fontSize: 24,
                    shadows: [
                      Shadow(
                        color: Colors.black.withOpacity(0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Year & Registration
                Row(
                  children: [
                    _buildBadge(
                      vehicle.annee?.toString() ?? l10n.notAvailable,
                    ),
                    const SizedBox(width: 8),
                    _buildBadge(
                      vehicle.immatriculation ?? l10n.notAvailable,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder(AppLocalizations l10n) {
    return Container(
      color: AppColors.surfaceContainerLow,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.car,
              size: 64,
              color: AppColors.outlineVariant,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.noImage,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: Colors.white.withOpacity(0.3),
        ),
      ),
      child: Text(
        text,
        style: AppTypography.labelLg.copyWith(
          color: Colors.white,
          fontSize: 12,
        ),
      ),
    );
  }
}

// ── Authenticated hero image ──
class _AuthenticatedHeroImage extends StatefulWidget {
  final String imageUrl;
  const _AuthenticatedHeroImage({required this.imageUrl});

  @override
  State<_AuthenticatedHeroImage> createState() =>
      _AuthenticatedHeroImageState();
}

class _AuthenticatedHeroImageState extends State<_AuthenticatedHeroImage> {
  late Future<ImageProvider> _imageFuture;

  @override
  void initState() {
    super.initState();
    _imageFuture = _loadImage();
  }

  @override
  void didUpdateWidget(covariant _AuthenticatedHeroImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _imageFuture = _loadImage();
    }
  }

  Future<ImageProvider> _loadImage() async {
    final token = await AuthService.getToken();
    final response = await http.get(
      Uri.parse(widget.imageUrl),
      headers: token != null ? {'Authorization': 'Bearer $token'} : null,
    );
    if (response.statusCode == 200) {
      return MemoryImage(response.bodyBytes);
    }
    throw Exception('Failed to load image: ${response.statusCode}');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return FutureBuilder<ImageProvider>(
      future: _imageFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            color: AppColors.surfaceContainerLow,
            child: const Center(
              child: CircularProgressIndicator(
                color: AppColors.deepNavy,
                strokeWidth: 2,
              ),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            color: AppColors.surfaceContainerLow,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.image_off,
                    size: 48,
                    color: AppColors.outlineVariant,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.couldNotLoadImage,
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.outline,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return Image(
          image: snapshot.data!,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
        );
      },
    );
  }
}