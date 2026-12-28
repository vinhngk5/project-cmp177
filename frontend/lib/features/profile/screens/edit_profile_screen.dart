import 'dart:async';
import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../auth/providers/auth_provider.dart';
import '../../seller/services/file_repository.dart';
import '../models/profile_models.dart';
import '../providers/profile_provider.dart';

/// Màn hình chỉnh sửa hồ sơ cá nhân và ảnh đại diện.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({
    super.key,
    this.profileProvider,
    this.fileRepository,
    this.imagePicker,
    this.initialProfile,
    this.demoModeOverride,
  });

  final ProfileProvider? profileProvider;
  final FileRepository? fileRepository;
  final ImagePicker? imagePicker;
  final MyProfile? initialProfile;
  final bool? demoModeOverride;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _schoolController = TextEditingController();
  final TextEditingController _bioController = TextEditingController();
  final TextEditingController _areaController = TextEditingController();

  MyProfile? _baseline;
  bool _isLoading = false;
  bool _isUploadingAvatar = false;
  bool _isSaving = false;
  bool _savedSuccessfully = false;

  String? _loadError;
  String? _saveError;
  String? _avatarError;
  String? _nameError;
  String? _schoolError;
  String? _bioError;
  String? _areaError;

  Uint8List? _newAvatarBytes;
  String? _newAvatarFileId;
  String? _lastAvatarFileName;
  String? _lastAvatarMimeType;
  FileRepository? _cachedFileRepo;

  ProfileProvider? get _profileProvider =>
      widget.profileProvider ?? _tryRead<ProfileProvider>(context);
  FileRepository? get _fileRepo =>
      widget.fileRepository ?? _cachedFileRepo ?? _tryRead<FileRepository>(context);
  ImagePicker get _picker => widget.imagePicker ?? ImagePicker();
  bool get _isDemoMode => widget.demoModeOverride ?? AppConfig.demoMode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cachedFileRepo = widget.fileRepository ?? _tryRead<FileRepository>(context);
  }

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onChanged);
    _schoolController.addListener(_onChanged);
    _bioController.addListener(_onChanged);
    _areaController.addListener(_onChanged);

    final seed = widget.initialProfile ?? _profileProvider?.profile;
    if (seed != null) {
      _applyBaseline(seed);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadProfile();
        }
      });
    }
  }

  @override
  void dispose() {
    if (!_savedSuccessfully && _newAvatarFileId != null) {
      unawaited(_deleteTempFileQuietly(_newAvatarFileId!, repoOverride: _cachedFileRepo));
    }
    _nameController.dispose();
    _schoolController.dispose();
    _bioController.dispose();
    _areaController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _applyBaseline(MyProfile profile) {
    _baseline = profile;
    _nameController.text = profile.displayName;
    _schoolController.text = profile.school ?? '';
    _bioController.text = profile.bio ?? '';
    _areaController.text = profile.defaultArea ?? '';
  }

  Future<void> _loadProfile() async {
    final provider = _profileProvider;
    if (provider == null) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    await provider.loadMyProfile(force: true);
    if (!mounted) return;
    if (provider.profile != null) {
      setState(() {
        _applyBaseline(provider.profile!);
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        _loadError =
            provider.errorMessage ?? 'Không thể tải thông tin hồ sơ cá nhân.';
      });
    }
  }

  bool get _hasChanges {
    final base = _baseline;
    if (base == null) return false;
    if (_newAvatarFileId != null) return true;
    if (_nameController.text.trim() != base.displayName.trim()) return true;
    if (_schoolController.text.trim() != (base.school ?? '').trim()) return true;
    if (_bioController.text.trim() != (base.bio ?? '').trim()) return true;
    if (_areaController.text.trim() != (base.defaultArea ?? '').trim()) {
      return true;
    }
    return false;
  }

  Future<void> _openAvatarPickerSheet() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              minTileHeight: 56,
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Chọn từ thư viện'),
              subtitle: const Text('Ảnh JPG, PNG, WebP (tối đa 2 MB)'),
              onTap: () => Navigator.of(ctx).pop('gallery'),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Chụp ảnh mới'),
              onTap: () => Navigator.of(ctx).pop('camera'),
            ),
            if (_isDemoMode) ...<Widget>[
              const Divider(height: 1),
              ListTile(
                minTileHeight: 56,
                leading: const Icon(
                  Icons.auto_awesome_outlined,
                  color: AppColors.warning,
                ),
                title: const Text('Dùng ảnh minh họa nhanh'),
                subtitle: const Text('Tạo ảnh đại diện mẫu hợp lệ'),
                onTap: () => Navigator.of(ctx).pop('demo'),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!mounted || choice == null) return;
    if (choice == 'demo') {
      final bytes = generateDemoSamplePngBytes(
        variantIndex: DateTime.now().second,
        width: 128,
        height: 128,
      );
      await _uploadAvatarBytes(
        bytes: bytes,
        fileName: 'avatar_demo.png',
        mimeType: 'image/png',
      );
      return;
    }

    try {
      final picked = await _picker.pickImage(
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (!mounted || picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final name = picked.name.trim().isNotEmpty
          ? picked.name.trim()
          : 'avatar.jpg';
      await _uploadAvatarBytes(
        bytes: bytes,
        fileName: name,
        mimeType: picked.mimeType,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể chọn ảnh đại diện lúc này.',
        type: AppSnackBarType.error,
      );
    }
  }

  Future<void> _uploadAvatarBytes({
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
  }) async {
    final repo = _fileRepo;
    if (repo == null) {
      setState(() => _avatarError = 'Không thể tải ảnh đại diện lúc này.');
      return;
    }

    if (bytes.length > FileRepository.maxAvatarImageBytes) {
      setState(() {
        _avatarError = 'Ảnh đại diện không được vượt quá 2 MB.';
      });
      return;
    }

    final previousTempId = _newAvatarFileId;
    setState(() {
      _isUploadingAvatar = true;
      _avatarError = null;
      _newAvatarBytes = bytes;
      _lastAvatarFileName = fileName;
      _lastAvatarMimeType = mimeType;
    });

    try {
      final uploaded = await repo.uploadImageBytes(
        bytes: bytes,
        fileName: fileName,
        purpose: 'avatar',
        mimeType: mimeType,
      );
      if (!mounted) {
        unawaited(_deleteTempFileQuietly(uploaded.id, repoOverride: repo));
        return;
      }
      setState(() {
        _newAvatarFileId = uploaded.id;
        _isUploadingAvatar = false;
        _avatarError = null;
      });
      if (previousTempId != null && previousTempId != uploaded.id) {
        unawaited(_deleteTempFileQuietly(previousTempId, repoOverride: repo));
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _isUploadingAvatar = false;
        _avatarError = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isUploadingAvatar = false;
        _avatarError = 'Tải ảnh đại diện thất bại. Vui lòng thử lại.';
      });
    }
  }

  Future<void> _deleteTempFileQuietly(
    String fileId, {
    FileRepository? repoOverride,
  }) async {
    final repo = repoOverride ?? _cachedFileRepo ?? widget.fileRepository;
    if (repo == null || fileId.isEmpty) return;
    try {
      await repo.deleteTemporaryFile(fileId);
    } catch (_) {
      // Bỏ qua lỗi dọn tệp tạm.
    }
  }

  bool _validate() {
    final name = _nameController.text.trim();
    final school = _schoolController.text.trim();
    final bio = _bioController.text.trim();
    final area = _areaController.text.trim();

    String? nameErr;
    if (name.length < 2 || name.length > 50) {
      nameErr = 'Tên hiển thị cần từ 2 đến 50 ký tự.';
    }

    String? schoolErr;
    if (school.length > 80) {
      schoolErr = 'Tên trường không được vượt quá 80 ký tự.';
    }

    String? bioErr;
    if (bio.length > 200) {
      bioErr = 'Giới thiệu không được vượt quá 200 ký tự.';
    }

    String? areaErr;
    if (area.isNotEmpty && (area.length < 2 || area.length > 60)) {
      areaErr = 'Khu vực mặc định cần từ 2 đến 60 ký tự.';
    }

    setState(() {
      _nameError = nameErr;
      _schoolError = schoolErr;
      _bioError = bioErr;
      _areaError = areaErr;
    });

    return nameErr == null &&
        schoolErr == null &&
        bioErr == null &&
        areaErr == null;
  }

  Future<void> _save() async {
    final base = _baseline;
    final provider = _profileProvider;
    if (base == null || provider == null || !_hasChanges || _isSaving) return;
    if (!_validate()) return;

    final name = _nameController.text.trim();
    final school = _schoolController.text.trim();
    final bio = _bioController.text.trim();
    final area = _areaController.text.trim();

    final payload = UpdateMyProfilePayload(
      includeDisplayName: name != base.displayName.trim(),
      displayName: name,
      includeSchool: school != (base.school ?? '').trim(),
      school: school,
      includeBio: bio != (base.bio ?? '').trim(),
      bio: bio,
      includeDefaultArea: area != (base.defaultArea ?? '').trim(),
      defaultArea: area,
      includeAvatarFileId: _newAvatarFileId != null,
      avatarFileId: _newAvatarFileId,
    );

    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    final result = await provider.updateMyProfile(payload);
    if (!mounted) return;

    if (!result.success) {
      setState(() {
        _isSaving = false;
        _saveError = result.errorMessage;
      });
      return;
    }

    _savedSuccessfully = true;
    final auth = _tryRead<AuthProvider>(context);
    if (auth != null) {
      unawaited(auth.refreshMe());
    }

    setState(() {
      _isSaving = false;
      _newAvatarFileId = null;
    });

    showAppSnackBar(
      context,
      'Đã lưu thay đổi hồ sơ.',
      type: AppSnackBarType.success,
    );
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final canSave = _hasChanges && !_isUploadingAvatar && !_isSaving;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.profile);
            }
          },
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Sửa hồ sơ'),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : _loadError != null && _baseline == null
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ErrorBanner(
                  message: _loadError!,
                  onRetry: _loadProfile,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              children: <Widget>[
                Center(
                  child: Column(
                    children: <Widget>[
                      Stack(
                        children: <Widget>[
                          Container(
                            width: 104,
                            height: 104,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _avatarError != null
                                    ? AppColors.danger
                                    : AppColors.primary,
                                width: 3,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: _newAvatarBytes != null
                                ? Image.memory(
                                    _newAvatarBytes!,
                                    width: 104,
                                    height: 104,
                                    fit: BoxFit.cover,
                                  )
                                : UserAvatar(
                                    displayName:
                                        _nameController.text.trim().isNotEmpty
                                        ? _nameController.text.trim()
                                        : (_baseline?.displayName ?? 'U'),
                                    imageUrl: _baseline?.avatarUrl,
                                    radius: 52,
                                  ),
                          ),
                          if (_isUploadingAvatar)
                            Positioned.fill(
                              child: ClipOval(
                                child: ColoredBox(
                                  color: AppColors.textPrimary.withValues(
                                    alpha: 0.45,
                                  ),
                                  child: const Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: AppColors.surface,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Semantics(
                              button: true,
                              label: 'Đổi ảnh đại diện',
                              child: InkWell(
                                onTap: _isUploadingAvatar
                                    ? null
                                    : _openAvatarPickerSheet,
                                customBorder: const CircleBorder(),
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.surface,
                                      width: 2,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt_rounded,
                                    color: AppColors.surface,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Ảnh đại diện tối đa 2 MB (JPG, PNG, WebP)',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (_avatarError != null) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          _avatarError!,
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (_newAvatarBytes != null &&
                            _lastAvatarFileName != null)
                          TextButton.icon(
                            onPressed: () => _uploadAvatarBytes(
                              bytes: _newAvatarBytes!,
                              fileName: _lastAvatarFileName!,
                              mimeType: _lastAvatarMimeType,
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Thử lại'),
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                AppTextField(
                  controller: _nameController,
                  label: 'Tên hiển thị *',
                  hintText: 'Nhập tên của bạn',
                  maxLength: 50,
                  showCounter: true,
                  errorText: _nameError,
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                  onChanged: (_) {
                    if (_nameError != null) {
                      setState(() => _nameError = null);
                    }
                  },
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _schoolController,
                  label: 'Trường học',
                  hintText: 'Ví dụ: ĐH Bách Khoa TP.HCM',
                  maxLength: 80,
                  showCounter: true,
                  helperText:
                      _baseline?.schoolDisclaimer ?? defaultSchoolDisclaimer,
                  errorText: _schoolError,
                  prefixIcon: const Icon(Icons.school_outlined),
                  onChanged: (_) {
                    if (_schoolError != null) {
                      setState(() => _schoolError = null);
                    }
                  },
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _bioController,
                  label: 'Giới thiệu',
                  hintText: 'Chia sẻ ngắn về bạn hoặc lịch giao dịch thuận tiện...',
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 200,
                  showCounter: true,
                  errorText: _bioError,
                  onChanged: (_) {
                    if (_bioError != null) {
                      setState(() => _bioError = null);
                    }
                  },
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _areaController,
                  label: 'Khu vực mặc định',
                  hintText: 'Ví dụ: Thủ Đức, Quận 10...',
                  maxLength: 60,
                  showCounter: true,
                  helperText: 'Chỉ ghi khu vực chung, không ghi địa chỉ nhà.',
                  errorText: _areaError,
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  onChanged: (_) {
                    if (_areaError != null) {
                      setState(() => _areaError = null);
                    }
                  },
                ),
                if (_saveError != null) ...<Widget>[
                  const SizedBox(height: 14),
                  ErrorBanner(
                    message: _saveError!,
                    onRetry: _save,
                  ),
                ],
              ],
            ),
      bottomNavigationBar: _baseline == null
          ? null
          : Container(
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: canSave ? _save : null,
                      child: _isSaving
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.surface,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text('Đang lưu...'),
                              ],
                            )
                          : const Text('Lưu'),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

T? _tryRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}
