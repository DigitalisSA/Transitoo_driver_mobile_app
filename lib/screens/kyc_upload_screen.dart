// lib/screens/kyc_upload_screen.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import '../core/l10n/app_localizations.dart';
import '../core/services/auth_service.dart';
import '../core/services/kyc_service.dart';
import '../core/services/user_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/widgets/custom_button.dart';
import '../core/services/kyc_cache_service.dart';
import 'home_screen.dart';

class KycUploadScreen extends StatefulWidget {
  const KycUploadScreen({super.key});

  @override
  State<KycUploadScreen> createState() => _KycUploadScreenState();
}

class _KycUploadScreenState extends State<KycUploadScreen> {
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  // Requirements from the backend — document_name and description
  // are displayed AS-IS (backend-controlled text).
  List<Map<String, dynamic>> _requirements = [];
  Map<String, File?> _selectedFiles = {};

  String? _token;
  String? _driverId;

  @override
  void initState() {
    super.initState();
    print('[KYC_UPLOAD_SCREEN] Initializing');
    _loadUserDataAndFetchRequirements();
  }

  Future<void> _loadUserDataAndFetchRequirements() async {
    print('[KYC_UPLOAD_SCREEN] Loading user data and requirements');

    _token = await AuthService.getToken();
    final user = await UserService.getUser();
    _driverId = user?['id']?.toString();

    print('[KYC_UPLOAD_SCREEN] User data: $user');
    print('[KYC_UPLOAD_SCREEN] Resolved driverId: $_driverId');

    if (_token == null || _driverId == null) {
      if (!mounted) return;
      final loc = AppLocalizations.of(context);
      setState(() {
        _isLoading = false;
        _errorMessage = loc.missingAuthData;
      });
      return;
    }

    await _fetchRequirements();
  }

  Future<void> _fetchRequirements() async {
    print('[KYC_UPLOAD_SCREEN] Fetching document requirements');
    final loc = AppLocalizations.of(context);

    final result = await KycService.getDocumentRequirements(token: _token!);

    if (!mounted) return;

    if (result['success'] == true) {
      final requirements = List<Map<String, dynamic>>.from(
        result['requirements'] ?? [],
      );

      print('[KYC_UPLOAD_SCREEN] Requirements loaded: ${requirements.length}');

      setState(() {
        _requirements = requirements;
        _isLoading = false;
      });
    } else {
      print(
          '[KYC_UPLOAD_SCREEN] Failed to fetch requirements: ${result['message']}');
      setState(() {
        _isLoading = false;
        // Backend message — displayed as-is
        _errorMessage =
            loc.backendMessage(result['message']);
      });
    }
  }

  Future<void> _pickImage(String requirementId, ImageSource source) async {
    print(
        '[KYC_UPLOAD_SCREEN] Picking image for requirement: $requirementId, source: $source');

    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: source,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 85,
    );

    if (pickedFile != null) {
      print('[KYC_UPLOAD_SCREEN] Image picked: ${pickedFile.path}');
      setState(() {
        _selectedFiles[requirementId] = File(pickedFile.path);
      });
    } else {
      print('[KYC_UPLOAD_SCREEN] No image selected');
    }
  }

  void _showImageSourceSheet(String requirementId) {
    final loc = AppLocalizations.of(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  loc.selectImageSource,
                  style: AppTypography.headlineMd.copyWith(fontSize: 18),
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.deepNavy.withOpacity(0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.camera,
                      color: AppColors.deepNavy,
                    ),
                  ),
                  title: Text(
                    loc.camera,
                    style: AppTypography.labelLg.copyWith(
                      color: AppColors.onSurface,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(requirementId, ImageSource.camera);
                  },
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.fleetGreen.withOpacity(0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.image,
                      color: AppColors.fleetGreen,
                    ),
                  ),
                  title: Text(
                    loc.gallery,
                    style: AppTypography.labelLg.copyWith(
                      color: AppColors.onSurface,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    _pickImage(requirementId, ImageSource.gallery);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleSubmit() async {
    print('[KYC_UPLOAD_SCREEN] Submitting documents');
    final loc = AppLocalizations.of(context);

    // Validate all required docs have files
    final missingDocs = _requirements.where((req) {
      final reqId = req['id'] as String;
      final isRequired = req['is_required'] == true;
      final hasFile = _selectedFiles[reqId] != null;
      return isRequired && !hasFile;
    }).toList();

    if (missingDocs.isNotEmpty) {
      // document_name comes from the backend — displayed as-is
      final missingNames =
          missingDocs.map((d) => d['document_name']).join(', ');
      print('[KYC_UPLOAD_SCREEN] Missing required docs: $missingNames');
      _showSnackBar(loc.pleaseUpload(missingNames), isError: true);
      return;
    }

    final documents = <Map<String, dynamic>>[];
    for (final req in _requirements) {
      final reqId = req['id'] as String;
      final file = _selectedFiles[reqId];
      if (file != null) {
        documents.add({
          'requirement_id': reqId,
          'file': file,
        });
      }
    }

    print('[KYC_UPLOAD_SCREEN] Submitting ${documents.length} documents');

    setState(() => _isSubmitting = true);

    final result = await KycService.uploadDocuments(
      driverId: _driverId!,
      documents: documents,
      token: _token!,
    );

    if (!mounted) return;

    setState(() => _isSubmitting = false);

    if (result['success'] == true) {
      print('[KYC_UPLOAD_SCREEN] Upload successful');
      _showSnackBar(loc.documentsSubmitted, isError: false);
      await KycCacheService.invalidate(_driverId!); // status changed → drop cache
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    } else {
      print('[KYC_UPLOAD_SCREEN] Upload failed: ${result['message']}');
      // Backend message — displayed as-is
      _showSnackBar(loc.backendMessage(result['message']), isError: true);
    }
  }

  void _showSnackBar(String message, {required bool isError}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.fleetGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  bool get _allRequiredFilesSelected {
    return _requirements.every((req) {
      final reqId = req['id'] as String;
      final isRequired = req['is_required'] == true;
      final hasFile = _selectedFiles[reqId] != null;
      return !isRequired || hasFile;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.deepNavy),
              )
            : _errorMessage != null
                ? _buildErrorState(loc)
                : _buildUploadForm(loc),
      ),
    );
  }

  Widget _buildErrorState(AppLocalizations loc) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circle_alert,
              size: 48,
              color: AppColors.error,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMd
                  .copyWith(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            CustomButton(
              text: loc.retry,
              onPressed: _loadUserDataAndFetchRequirements,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUploadForm(AppLocalizations loc) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.navOrange.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.file_text,
                        color: AppColors.navOrange,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.kycVerification,
                            style: AppTypography.headlineLgMobile
                                .copyWith(fontSize: 22),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            loc.uploadRequiredDocs,
                            style: AppTypography.bodySm.copyWith(
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Document requirements count
                Text(
                  loc.requiredDocuments(_requirements.length),
                  style: AppTypography.labelLg.copyWith(
                    fontSize: 16,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 12),

                // Document cards
                ..._requirements.map((req) => _buildDocumentCard(req, loc)),

                const SizedBox(height: 32),

                // Submit button
                CustomButton(
                  text: loc.submitDocuments,
                  onPressed:
                      _allRequiredFilesSelected ? _handleSubmit : null,
                  isLoading: _isSubmitting,
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentCard(
      Map<String, dynamic> requirement, AppLocalizations loc) {
    final reqId = requirement['id'] as String;

    // ── Backend text — displayed as-is ──
    final docName =
        requirement['document_name'] as String? ?? 'Document';
    final description = requirement['description'] as String? ?? '';

    final isRequired = requirement['is_required'] == true;
    final selectedFile = _selectedFiles[reqId];
    final bool hasFile = selectedFile != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasFile
              ? AppColors.fleetGreen.withOpacity(0.5)
              : AppColors.outlineVariant.withOpacity(0.4),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // document_name from backend — as-is
                        Text(
                          docName,
                          style: AppTypography.labelLg.copyWith(
                            fontSize: 15,
                            color: AppColors.onSurface,
                          ),
                        ),
                        if (isRequired) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.navOrange.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              loc.required,
                              style: AppTypography.labelLg.copyWith(
                                color: AppColors.navOrange,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      // description from backend — as-is
                      Text(
                        description,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasFile)
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.fleetGreen.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.check,
                    color: AppColors.fleetGreen,
                    size: 18,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Upload area or preview
          GestureDetector(
            onTap: () => _showImageSourceSheet(reqId),
            child: Container(
              width: double.infinity,
              height: hasFile ? 160 : 100,
              decoration: BoxDecoration(
                color: hasFile
                    ? AppColors.fleetGreen.withOpacity(0.05)
                    : AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasFile
                      ? AppColors.fleetGreen.withOpacity(0.3)
                      : AppColors.outlineVariant.withOpacity(0.3),
                  width: 1.5,
                ),
              ),
              child: hasFile
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(selectedFile, fit: BoxFit.cover),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: GestureDetector(
                              onTap: () {
                                print(
                                    '[KYC_UPLOAD_SCREEN] Removing file for $reqId');
                                setState(() {
                                  _selectedFiles.remove(reqId);
                                });
                              },
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color:
                                      Colors.black.withOpacity(0.6),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  LucideIcons.x,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.cloud_upload,
                          size: 28,
                          color: AppColors.onSurfaceVariant
                              .withOpacity(0.5),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          loc.tapToUpload,
                          style: AppTypography.bodySm.copyWith(
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}