// lib/core/widgets/vehicle/vehicle_document_tile.dart
// Document tile with icon, title, type and view action. FULLY LOCALIZED.
// Backend sentinels ('Document' / 'Unknown') are translated at DISPLAY
// time only — the model keeps the raw API values.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/models/vehicle_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

class VehicleDocumentTile extends StatelessWidget {
  final VehicleDocument document;
  const VehicleDocumentTile({super.key, required this.document});

  static String displayTitle(VehicleDocument doc, AppLocalizations l10n) {
    final t = doc.title.trim();
    if (t.isEmpty || t == 'Document') return l10n.documentFallback;
    return t;
  }

  static String displayType(VehicleDocument doc, AppLocalizations l10n) {
    final t = doc.type.trim();
    if (t.isEmpty || t == 'Unknown') return l10n.unknownStatus;
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final hasUrl = document.hasUrl;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.outlineVariant.withOpacity(0.3),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hasUrl
                  ? AppColors.fleetGreen.withOpacity(0.12)
                  : AppColors.surfaceContainerLow,
            ),
            child: Icon(
              LucideIcons.file_text,
              color: hasUrl ? AppColors.fleetGreen : AppColors.outline,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayTitle(document, l10n),
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 15,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  displayType(document, l10n),
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (hasUrl)
            GestureDetector(
              onTap: () => _openDocument(context),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.fleetGreen.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n.viewDocument,
                  style: AppTypography.labelLg.copyWith(
                    color: AppColors.fleetGreen,
                    fontSize: 12,
                  ),
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                l10n.unavailableDocument,
                style: AppTypography.labelMd.copyWith(
                  color: AppColors.outline,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _openDocument(BuildContext context) {
    if (document.url == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DocumentPreviewSheet(document: document),
    );
  }
}

class _DocumentPreviewSheet extends StatelessWidget {
  final VehicleDocument document;
  const _DocumentPreviewSheet({required this.document});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isImage = document.url!.toLowerCase().endsWith('.jpg') ||
        document.url!.toLowerCase().endsWith('.jpeg') ||
        document.url!.toLowerCase().endsWith('.png');

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              VehicleDocumentTile.displayTitle(document, l10n),
              style: AppTypography.headlineMd,
            ),
            const SizedBox(height: 4),
            Text(
              VehicleDocumentTile.displayType(document, l10n),
              style: AppTypography.bodySm.copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            if (isImage)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  document.url!,
                  height: 200,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    const Icon(
                      LucideIcons.file_text,
                      size: 48,
                      color: AppColors.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.previewNotAvailable,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: document.url!));
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.urlCopied)),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.deepNavy,
                      side: BorderSide(color: AppColors.outlineVariant),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(l10n.copyUrl),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.deepNavy,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(l10n.close),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}