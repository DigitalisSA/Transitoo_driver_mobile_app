// Horizontal photo gallery with Hero animation + fullscreen viewer.
// FIXED: Uses Image.network with Authorization headers for protected endpoints.

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_lucide/flutter_lucide.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/models/vehicle_model.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../../screens/photo_viewer_screen.dart';

class VehiclePhotoGallery extends StatelessWidget {
  final List<VehiclePhoto> photos;

  const VehiclePhotoGallery({super.key, required this.photos});

  /// Build the full image URL from the photo_url path
  String _buildImageUrl(String photoUrl) {
    if (photoUrl.startsWith('http')) return photoUrl;
    final filename = photoUrl.split('/').last;
    return '${ApiConstants.vehiclebaseUrl}/api/vehicules/photos/$filename';
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 120,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final photo = photos[index];
          final imageUrl = _buildImageUrl(photo.url);

          return GestureDetector(
            onTap: () => _openPhotoViewer(context, index),
            child: Hero(
              tag: 'vehicle_photo_${photo.id}',
              child: Container(
                width: 160,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: AppColors.surfaceContainerLow,
                ),
                clipBehavior: Clip.antiAlias,
                child: _AuthenticatedImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openPhotoViewer(BuildContext context, int index) {
    final imageUrls = photos.map((p) => _buildImageUrl(p.url)).toList();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhotoViewerScreen(
          imageUrls: imageUrls,
          initialIndex: index,
        ),
      ),
    );
  }
}

// ── Authenticated image widget ──
// Fetches image bytes with Bearer token and renders via Image.memory.
// Falls back to a placeholder on error.

class _AuthenticatedImage extends StatefulWidget {
  final String imageUrl;
  final BoxFit fit;

  const _AuthenticatedImage({
    required this.imageUrl,
    this.fit = BoxFit.cover,
  });

  @override
  State<_AuthenticatedImage> createState() => _AuthenticatedImageState();
}

class _AuthenticatedImageState extends State<_AuthenticatedImage> {
  late Future<ImageProvider> _imageFuture;

  @override
  void initState() {
    super.initState();
    _imageFuture = _loadImage();
  }

  @override
  void didUpdateWidget(covariant _AuthenticatedImage oldWidget) {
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
    return FutureBuilder<ImageProvider>(
      future: _imageFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            color: AppColors.surfaceContainerLow,
            child: const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.deepNavy,
              ),
            ),
          );
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return Container(
            color: AppColors.surfaceContainerLow,
            child: const Center(
              child: Icon(
                LucideIcons.image_off,
                color: AppColors.outline,
              ),
            ),
          );
        }

        return Image(
          image: snapshot.data!,
          fit: widget.fit,
          width: double.infinity,
          height: double.infinity,
        );
      },
    );
  }
}