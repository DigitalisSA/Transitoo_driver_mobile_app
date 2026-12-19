// lib/screens/kyc_status_screen.dart
// Shows submitted KYC documents for the logged-in driver.
// Fetches from /api/kyc/pending, filters by owner_id, and allows preview.
// FULLY LOCALIZED: titles, statuses, fallbacks, errors, preview sheet.
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/constants/api_constants.dart';
import '../core/l10n/app_localizations.dart';
import '../core/services/kyc_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

class KycStatusScreen extends StatefulWidget {
  final String driverId;
  final String token;

  const KycStatusScreen({
    super.key,
    required this.driverId,
    required this.token,
  });

  @override
  State<KycStatusScreen> createState() => _KycStatusScreenState();
}

class _KycStatusScreenState extends State<KycStatusScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _documents = [];
  String _kycStatus = 'PENDING';

  @override
  void initState() {
    super.initState();
    _fetchKycProfile();
  }

  Future<void> _fetchKycProfile() async {
    final l10n = AppLocalizations.of(context);
    print('[KYC_STATUS] Fetching pending KYC profiles for driver: ${widget.driverId}');

    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    final result = await KycService.getPendingKycProfiles(token: widget.token);
    if (!mounted) return;

    if (result['success'] == true) {
      final List<dynamic> profiles = result['data'] ?? [];
      final profile = profiles.cast<Map<String, dynamic>>().firstWhere(
            (p) => p['owner_type'] == 'DRIVER' && p['owner_id'] == widget.driverId,
            orElse: () => {},
          );

      if (profile.isNotEmpty) {
        print('[KYC_STATUS] Found profile with '
            '${(profile['documents'] as List?)?.length ?? 0} documents');
        setState(() {
          _kycStatus = profile['kyc_status'] ?? 'PENDING';
          _documents = List<Map<String, dynamic>>.from(profile['documents'] ?? []);
          _isLoading = false;
        });
      } else {
        print('[KYC_STATUS] No matching profile found');
        setState(() {
          _errorMessage = l10n.noKycProfileFound;
          _isLoading = false;
        });
      }
    } else {
      print('[KYC_STATUS] Failed to fetch: ${result['message']}');
      final msg = result['message']?.toString();
      setState(() {
        _errorMessage = (msg != null && msg.isNotEmpty)
            ? l10n.backendMessage(msg)
            : l10n.failedToLoadKyc;
        _isLoading = false;
      });
    }
  }

  void _previewDocument(String documentId, String documentName) {
    final url = '${ApiConstants.profilerUrl}/api/documents/$documentId/preview';
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
            maxWidth: MediaQuery.of(context).size.width * 0.9,
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      documentName,
                      style: AppTypography.labelLg.copyWith(fontSize: 16),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: FutureBuilder<http.Response>(
                  future: http.get(
                    Uri.parse(url),
                    headers: {'Authorization': 'Bearer ${widget.token}'},
                  ).timeout(const Duration(seconds: 30)),
                  builder: (context, snapshot) {
                    final l10n = AppLocalizations.of(context);
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SizedBox(
                        height: 200,
                        child: Center(
                          child: CircularProgressIndicator(color: AppColors.deepNavy),
                        ),
                      );
                    }
                    if (snapshot.hasError ||
                        snapshot.data == null ||
                        snapshot.data!.statusCode != 200) {
                      return SizedBox(
                        height: 200,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.file,
                                  size: 48, color: AppColors.outline),
                              const SizedBox(height: 12),
                              Text(
                                l10n.unableToLoadPreview,
                                style: AppTypography.bodySm
                                    .copyWith(color: AppColors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        snapshot.data!.bodyBytes,
                        fit: BoxFit.contain,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color get _statusColor {
    switch (_kycStatus.toUpperCase()) {
      case 'APPROVED':
        return AppColors.fleetGreen;
      case 'REJECTED':
        return AppColors.error;
      default:
        return AppColors.navOrange;
    }
  }

  IconData get _statusIcon {
    switch (_kycStatus.toUpperCase()) {
      case 'APPROVED':
        return LucideIcons.check;
      case 'REJECTED':
        return LucideIcons.circle;
      default:
        return LucideIcons.clock;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrow_left, color: AppColors.onSurface),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          l10n.myKycDocuments,
          style: AppTypography.labelLg.copyWith(
            fontSize: 18,
            color: AppColors.onSurface,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.deepNavy),
              )
            : _errorMessage != null
                ? _buildErrorState(l10n)
                : _buildDocumentsList(l10n),
      ),
    );
  }

  Widget _buildErrorState(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(LucideIcons.circle_alert, size: 48, color: AppColors.error),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _fetchKycProfile,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.deepNavy,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              ),
              child: Text(
                l10n.retry,
                style: AppTypography.labelLg.copyWith(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentsList(AppLocalizations l10n) {
    if (_documents.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(LucideIcons.file, size: 48, color: AppColors.outline),
            const SizedBox(height: 16),
            Text(
              l10n.noDocumentsFound,
              style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    final color = _statusColor;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Status Card ──
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withOpacity(0.3)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(_statusIcon, color: color, size: 24),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.kycStatusLabel,
                              style: AppTypography.labelLg.copyWith(
                                fontSize: 14,
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              l10n.kycStatusDisplay(_kycStatus),
                              style: AppTypography.headlineMd.copyWith(
                                fontSize: 18,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  l10n.submittedDocuments(_documents.length),
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 16,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                ..._documents.map((doc) => _buildDocumentCard(doc, l10n)),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentCard(Map<String, dynamic> doc, AppLocalizations l10n) {
    final rawName = doc['document_name']?.toString() ?? '';
    final docName = rawName.isEmpty ? l10n.documentFallback : rawName;
    final docId = doc['id']?.toString() ?? '';
    final verificationStatus =
        doc['verification_status']?.toString() ?? 'PENDING_REVIEW';
    final versions = doc['versions'] as List<dynamic>?;
    final latestVersion = versions?.isNotEmpty == true ? versions!.first : null;
    final rawFileName = latestVersion?['file_name']?.toString() ?? '';
    final fileName = rawFileName.isEmpty ? l10n.unknownFile : rawFileName;

    Color statusColor;
    IconData statusIcon;
    switch (verificationStatus.toUpperCase()) {
      case 'APPROVED':
        statusColor = AppColors.fleetGreen;
        statusIcon = LucideIcons.check;
        break;
      case 'REJECTED':
        statusColor = AppColors.error;
        statusIcon = LucideIcons.circle;
        break;
      default:
        statusColor = AppColors.navOrange;
        statusIcon = LucideIcons.clock;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.outlineVariant.withOpacity(0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.deepNavy.withOpacity(0.08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.file_text,
                  color: AppColors.deepNavy,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      docName,
                      style: AppTypography.labelLg.copyWith(
                        fontSize: 15,
                        color: AppColors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      fileName,
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 12, color: statusColor),
                    const SizedBox(width: 4),
                    Text(
                      l10n.kycStatusDisplay(verificationStatus),
                      style: AppTypography.labelMd.copyWith(
                        fontSize: 11,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: docId.isNotEmpty
                  ? () => _previewDocument(docId, docName)
                  : null,
              icon: const Icon(LucideIcons.eye, size: 16),
              label: Text(
                l10n.previewDocument,
                style: AppTypography.labelLg.copyWith(fontSize: 14),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.deepNavy,
                side: BorderSide(color: AppColors.deepNavy.withOpacity(0.3)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}