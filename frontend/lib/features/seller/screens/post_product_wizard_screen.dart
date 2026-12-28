import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/condition_chip.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/error_banner.dart';
import '../../../core/widgets/product_card.dart';
import '../../products/models/product_models.dart';
import '../../products/services/product_repository.dart';
import '../models/seller_models.dart';
import '../services/file_repository.dart';
import '../services/seller_repository.dart';

/// Màn hình hướng dẫn 3 bước đăng tin mới hoặc chỉnh sửa tin đăng của người bán.
class PostProductWizardScreen extends StatefulWidget {
  const PostProductWizardScreen({
    super.key,
    this.productId,
    this.sellerRepository,
    this.fileRepository,
    this.productRepository,
    this.imagePicker,
    this.initialProduct,
    this.initialCategories,
    this.demoModeOverride,
  });

  /// Truyền [productId] khi mở ở chế độ chỉnh sửa tin đã đăng.
  final String? productId;
  final SellerRepository? sellerRepository;
  final FileRepository? fileRepository;
  final ProductRepository? productRepository;
  final ImagePicker? imagePicker;
  final ProductDetail? initialProduct;
  final List<CategoryItem>? initialCategories;
  final bool? demoModeOverride;

  bool get isEditing => productId != null && productId!.trim().isNotEmpty;

  @override
  State<PostProductWizardScreen> createState() =>
      _PostProductWizardScreenState();
}

class _DraftImage {
  _DraftImage({
    required this.localKey,
    required this.fileName,
    this.fileId,
    this.remoteUrl,
    this.localBytes,
    this.mimeType,
    this.isExisting = false,
    this.isUploading = false,
  });

  final String localKey;
  final String fileName;
  String? fileId;
  String? remoteUrl;
  Uint8List? localBytes;
  String? mimeType;
  final bool isExisting;
  bool isUploading;
  double uploadProgress = 0;
  String? errorMessage;

  bool get isUploaded =>
      fileId != null && fileId!.isNotEmpty && !isUploading && errorMessage == null;
}

class _PostProductWizardScreenState extends State<PostProductWizardScreen> {
  static const int _maxImages = 5;
  static const int _maxPriceVnd = 100000000;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _areaController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();

  final List<_DraftImage> _images = <_DraftImage>[];
  List<String> _initialExistingFileIds = const <String>[];
  List<CategoryItem> _categories = const <CategoryItem>[];

  CategoryItem? _selectedCategory;
  String _selectedCondition = 'GOOD';
  bool _isFree = false;
  bool _negotiable = false;

  int _currentStep = 0;
  int _keyCounter = 0;
  int _demoVariantCounter = 0;

  bool _isInitializing = false;
  bool _isLoadingCategories = false;
  bool _isSubmitting = false;
  bool _isDirty = false;
  bool _allowPop = false;
  bool _isExiting = false;
  bool _editBlocked = false;

  String? _initErrorMessage;
  String? _categoriesError;
  String? _step1Error;
  String? _step2TitleError;
  String? _step2CategoryError;
  String? _step2PriceError;
  String? _step2AreaError;
  String? _step2DescriptionError;
  String? _submitErrorMessage;

  ProductWriteResult? _createdResult;
  ProductDetail? _editingDetail;
  FileRepository? _cachedFileRepo;

  SellerRepository? get _sellerRepo =>
      widget.sellerRepository ?? _tryRead<SellerRepository>(context);
  FileRepository? get _fileRepo =>
      widget.fileRepository ?? _cachedFileRepo ?? _tryRead<FileRepository>(context);
  ProductRepository? get _productRepo =>
      widget.productRepository ?? _tryRead<ProductRepository>(context);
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
    _titleController.addListener(_onTextFieldChanged);
    _priceController.addListener(_onTextFieldChanged);
    _areaController.addListener(_onTextFieldChanged);
    _descriptionController.addListener(_onTextFieldChanged);

    if (widget.initialCategories != null) {
      _categories = widget.initialCategories!;
    }

    if (widget.initialProduct != null) {
      _applyInitialProduct(widget.initialProduct!);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bootstrap();
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _priceController.dispose();
    _areaController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _onTextFieldChanged() {
    if (!_isDirty && !_isInitializing) {
      _isDirty = true;
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _bootstrap() async {
    final needsCategories = _categories.isEmpty;
    final needsProduct = widget.isEditing && _editingDetail == null;

    if (!needsCategories && !needsProduct) {
      _matchCategoryByDetail();
      return;
    }

    setState(() {
      _isInitializing = needsProduct;
      _initErrorMessage = null;
    });

    final futures = <Future<void>>[];
    if (needsCategories) {
      futures.add(_loadCategories());
    }
    if (needsProduct) {
      futures.add(_loadProductForEdit());
    }
    await Future.wait(futures);

    if (!mounted) return;
    _matchCategoryByDetail();
    setState(() {
      _isInitializing = false;
    });
  }

  Future<void> _loadCategories() async {
    final repo = _productRepo;
    if (repo == null) return;
    if (mounted) {
      setState(() {
        _isLoadingCategories = true;
        _categoriesError = null;
      });
    }
    try {
      final list = await repo.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = list;
        _isLoadingCategories = false;
        _categoriesError = null;
      });
      _matchCategoryByDetail();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingCategories = false;
        _categoriesError = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingCategories = false;
        _categoriesError = 'Không thể tải danh sách danh mục. Vui lòng thử lại.';
      });
    }
  }

  Future<void> _loadProductForEdit() async {
    final repo = _productRepo;
    final productId = widget.productId?.trim() ?? '';
    if (repo == null || productId.isEmpty) {
      setState(() {
        _initErrorMessage = 'Không thể khởi tạo dữ liệu tin đăng.';
      });
      return;
    }
    try {
      final detail = await repo.getProductDetail(productId);
      if (!mounted) return;
      _applyInitialProduct(detail);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _initErrorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initErrorMessage = 'Không thể tải thông tin tin đăng cần sửa.';
      });
    }
  }

  void _applyInitialProduct(ProductDetail detail) {
    _editingDetail = detail;
    final statusUpper = detail.status.trim().toUpperCase();
    _editBlocked =
        statusUpper == 'SOLD' ||
        statusUpper == 'BLOCKED' ||
        statusUpper == 'DELETED';

    _titleController.text = detail.title;
    _descriptionController.text = detail.description;
    _areaController.text = detail.area ?? '';
    _selectedCondition = detail.condition.trim().isEmpty
        ? 'GOOD'
        : detail.condition.toUpperCase();
    _isFree = detail.priceVnd == 0;
    _priceController.text = detail.priceVnd > 0 ? '${detail.priceVnd}' : '';
    _negotiable = detail.negotiable && !_isFree;

    _selectedCategory = CategoryItem(
      id: detail.category.id,
      name: detail.category.name,
      iconKey: 'category',
    );

    _images.clear();
    final initialIds = <String>[];
    for (final img in detail.images) {
      final extractedFileId = extractFileIdFromUrl(img.url);
      if (extractedFileId != null && extractedFileId.isNotEmpty) {
        initialIds.add(extractedFileId);
      }
      _images.add(
        _DraftImage(
          localKey: 'existing_${++_keyCounter}',
          fileName: 'image_${img.position + 1}.jpg',
          fileId: extractedFileId,
          remoteUrl: img.url,
          isExisting: true,
        ),
      );
    }
    _initialExistingFileIds = List<String>.unmodifiable(initialIds);
    _isDirty = false;
  }

  void _matchCategoryByDetail() {
    final detail = _editingDetail;
    if (detail == null || _categories.isEmpty) return;
    for (final cat in _categories) {
      if (cat.id == detail.category.id) {
        _selectedCategory = cat;
        break;
      }
    }
  }

  Future<void> _showImageSourceSheet() async {
    if (_images.length >= _maxImages) {
      showAppSnackBar(
        context,
        'Mỗi tin đăng tối đa $_maxImages ảnh.',
        type: AppSnackBarType.info,
      );
      return;
    }

    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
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
                subtitle: const Text('Hỗ trợ JPG, PNG, WebP (tối đa 5 MB)'),
                onTap: () => Navigator.of(ctx).pop('gallery'),
              ),
              ListTile(
                minTileHeight: 56,
                leading: const Icon(
                  Icons.photo_camera_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Chụp ảnh mới'),
                subtitle: const Text('Chụp rõ sản phẩm ở nơi đủ sáng'),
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
                  subtitle: const Text('Tạo ảnh mẫu hợp lệ để thử đăng tin ngay'),
                  onTap: () => Navigator.of(ctx).pop('demo'),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    if (action == 'gallery') {
      await _pickFromGallery();
    } else if (action == 'camera') {
      await _pickFromCamera();
    } else if (action == 'demo') {
      await _addDemoSampleImage();
    }
  }

  Future<void> _pickFromGallery() async {
    final remaining = _maxImages - _images.length;
    if (remaining <= 0) return;

    try {
      final List<XFile> picked;
      if (remaining == 1) {
        final single = await _picker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 85,
        );
        picked = single != null ? <XFile>[single] : const <XFile>[];
      } else {
        picked = await _picker.pickMultiImage(
          imageQuality: 85,
          limit: remaining,
        );
      }
      if (!mounted || picked.isEmpty) return;

      for (final file in picked.take(remaining)) {
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        final name = file.name.trim().isNotEmpty ? file.name.trim() : 'photo.jpg';
        unawaited(
          _appendAndUploadImage(
            bytes: bytes,
            fileName: name,
            mimeType: file.mimeType,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể mở thư viện ảnh trên thiết bị này.',
        type: AppSnackBarType.error,
      );
    }
  }

  Future<void> _pickFromCamera() async {
    if (_images.length >= _maxImages) return;
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (!mounted || file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final name = file.name.trim().isNotEmpty ? file.name.trim() : 'camera.jpg';
      await _appendAndUploadImage(
        bytes: bytes,
        fileName: name,
        mimeType: file.mimeType,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Không thể mở máy ảnh trên thiết bị này.',
        type: AppSnackBarType.error,
      );
    }
  }

  Future<void> _addDemoSampleImage() async {
    if (_images.length >= _maxImages) {
      showAppSnackBar(
        context,
        'Mỗi tin đăng tối đa $_maxImages ảnh.',
        type: AppSnackBarType.info,
      );
      return;
    }
    final variant = _demoVariantCounter++;
    final bytes = generateDemoSamplePngBytes(variantIndex: variant);
    await _appendAndUploadImage(
      bytes: bytes,
      fileName: 'mau_san_pham_${variant + 1}.png',
      mimeType: 'image/png',
    );
  }

  Future<void> _appendAndUploadImage({
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
  }) async {
    if (_images.length >= _maxImages) return;

    final draft = _DraftImage(
      localKey: 'draft_${++_keyCounter}',
      fileName: fileName,
      localBytes: bytes,
      mimeType: mimeType,
      isUploading: true,
    );
    setState(() {
      _images.add(draft);
      _step1Error = null;
      _isDirty = true;
    });

    await _uploadDraftImage(draft);
  }

  Future<void> _uploadDraftImage(_DraftImage draft) async {
    final repo = _fileRepo;
    final bytes = draft.localBytes;
    if (repo == null || bytes == null) {
      setState(() {
        draft.isUploading = false;
        draft.errorMessage = 'Chưa sẵn sàng để tải ảnh lên.';
      });
      return;
    }

    setState(() {
      draft.isUploading = true;
      draft.uploadProgress = 0;
      draft.errorMessage = null;
    });

    try {
      final uploaded = await repo.uploadImageBytes(
        bytes: bytes,
        fileName: draft.fileName,
        purpose: 'product',
        mimeType: draft.mimeType,
        onSendProgress: (sent, total) {
          if (!mounted || total <= 0) return;
          setState(() {
            draft.uploadProgress = (sent / total).clamp(0.0, 1.0);
          });
        },
      );
      if (!mounted || _isExiting || !_images.contains(draft)) {
        // Người dùng đã xóa ảnh hoặc thoát màn hình trong lúc đang tải -> dọn tệp tạm.
        unawaited(_deleteTempFileQuietly(uploaded.id, repoOverride: repo));
        return;
      }
      setState(() {
        draft.fileId = uploaded.id;
        draft.isUploading = false;
        draft.uploadProgress = 1;
        draft.errorMessage = null;
        _step1Error = null;
      });
    } on ApiException catch (error) {
      if (!mounted || !_images.contains(draft)) return;
      setState(() {
        draft.isUploading = false;
        draft.errorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted || !_images.contains(draft)) return;
      setState(() {
        draft.isUploading = false;
        draft.errorMessage = 'Tải ảnh thất bại. Chạm để thử lại.';
      });
    }
  }

  Future<void> _removeImage(_DraftImage draft) async {
    final fileIdToDelete = (!draft.isExisting && draft.fileId != null)
        ? draft.fileId
        : null;
    setState(() {
      _images.remove(draft);
      _isDirty = true;
    });
    if (fileIdToDelete != null) {
      await _deleteTempFileQuietly(fileIdToDelete);
    }
  }

  void _setAsCover(_DraftImage draft) {
    final index = _images.indexOf(draft);
    if (index <= 0) return;
    setState(() {
      _images.removeAt(index);
      _images.insert(0, draft);
      _isDirty = true;
    });
  }

  Future<void> _deleteTempFileQuietly(
    String fileId, {
    FileRepository? repoOverride,
  }) async {
    final repo = repoOverride ?? _cachedFileRepo ?? widget.fileRepository;
    if (repo == null || fileId.trim().isEmpty) return;
    try {
      await repo.deleteTemporaryFile(fileId);
    } catch (_) {
      // Bỏ qua lỗi dọn tệp tạm trên nền.
    }
  }

  Future<void> _cleanupUploadedTempImages() async {
    final tempIds = _images
        .where((img) => !img.isExisting && img.fileId != null)
        .map((img) => img.fileId!)
        .toList(growable: false);
    for (final id in tempIds) {
      unawaited(_deleteTempFileQuietly(id));
    }
  }

  bool _validateStep1() {
    if (_images.any((img) => img.isUploading)) {
      setState(() {
        _step1Error = 'Vui lòng chờ ảnh tải lên hoàn tất trước khi tiếp tục.';
      });
      return false;
    }
    if (_images.any((img) => img.errorMessage != null)) {
      setState(() {
        _step1Error = 'Vui lòng thử lại hoặc xóa các ảnh đang bị lỗi.';
      });
      return false;
    }
    final validCount = _images.where((img) => img.isUploaded).length;
    if (validCount == 0) {
      setState(() {
        _step1Error = 'Vui lòng thêm ít nhất 1 ảnh cho sản phẩm.';
      });
      return false;
    }
    setState(() => _step1Error = null);
    return true;
  }

  bool _validateStep2() {
    final title = _titleController.text.trim();
    final area = _areaController.text.trim();
    final description = _descriptionController.text.trim();
    final parsedPrice = _parsePriceVnd();

    String? titleErr;
    if (title.length < 5) {
      titleErr = 'Tiêu đề cần từ 5 đến 100 ký tự.';
    } else if (title.length > 100) {
      titleErr = 'Tiêu đề không được vượt quá 100 ký tự.';
    }

    String? categoryErr;
    if (_selectedCategory == null || _selectedCategory!.id.trim().isEmpty) {
      categoryErr = 'Vui lòng chọn danh mục cho sản phẩm.';
    }

    String? priceErr;
    if (!_isFree) {
      if (parsedPrice == null) {
        priceErr = 'Vui lòng nhập giá bán hợp lệ (hoặc bật "Cho tặng").';
      } else if (parsedPrice < 0 || parsedPrice > _maxPriceVnd) {
        priceErr = 'Giá phải từ 0 đến 100.000.000 đ.';
      }
    }

    String? areaErr;
    if (area.length < 2) {
      areaErr = 'Khu vực chung cần từ 2 đến 60 ký tự.';
    } else if (area.length > 60) {
      areaErr = 'Khu vực không được vượt quá 60 ký tự.';
    }

    String? descErr;
    if (description.length < 10) {
      descErr = 'Mô tả chi tiết cần ít nhất 10 ký tự.';
    } else if (description.length > 2000) {
      descErr = 'Mô tả không được vượt quá 2000 ký tự.';
    }

    setState(() {
      _step2TitleError = titleErr;
      _step2CategoryError = categoryErr;
      _step2PriceError = priceErr;
      _step2AreaError = areaErr;
      _step2DescriptionError = descErr;
    });

    return titleErr == null &&
        categoryErr == null &&
        priceErr == null &&
        areaErr == null &&
        descErr == null;
  }

  int? _parsePriceVnd() {
    if (_isFree) return 0;
    final digits = _priceController.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return int.tryParse(digits);
  }

  void _goNextStep() {
    if (_currentStep == 0) {
      if (!_validateStep1()) return;
      setState(() => _currentStep = 1);
      return;
    }
    if (_currentStep == 1) {
      if (!_validateStep2()) return;
      setState(() => _currentStep = 2);
    }
  }

  void _goPreviousStep() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      _requestExit();
    }
  }

  Future<void> _requestExit() async {
    if (!_isDirty || _createdResult != null || _allowPop) {
      _closeScreen();
      return;
    }

    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bạn có thay đổi chưa lưu'),
        content: const Text(
          'Nếu thoát lúc này, thông tin bạn đang nhập sẽ không được giữ lại.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Tiếp tục chỉnh sửa'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.surface,
              minimumSize: const Size(96, 44),
            ),
            child: const Text('Thoát'),
          ),
        ],
      ),
    );

    if (shouldLeave == true && mounted) {
      _isExiting = true;
      await _cleanupUploadedTempImages();
      if (!mounted) return;
      _closeScreen();
    }
  }

  void _closeScreen() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.home);
      }
    });
  }

  Future<void> _openCategorySheet() async {
    if (_categories.isEmpty && !_isLoadingCategories) {
      await _loadCategories();
    }
    if (!mounted) return;

    final picked = await showModalBottomSheet<CategoryItem>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    'Chọn danh mục',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Divider(height: 1),
                if (_categories.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: ErrorBanner(
                      message:
                          _categoriesError ??
                          'Hiện chưa có danh mục khả dụng.',
                      onRetry: () async {
                        Navigator.of(ctx).pop();
                        await _loadCategories();
                        if (mounted) {
                          unawaited(_openCategorySheet());
                        }
                      },
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _categories.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final cat = _categories[index];
                        final selected = _selectedCategory?.id == cat.id;
                        return ListTile(
                          minTileHeight: 56,
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.primary
                                  : AppColors.primaryContainer,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              cat.icon,
                              size: 20,
                              color: selected
                                  ? AppColors.surface
                                  : AppColors.primary,
                            ),
                          ),
                          title: Text(
                            cat.name,
                            style: TextStyle(
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          trailing: selected
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.primary,
                                )
                              : null,
                          onTap: () => Navigator.of(ctx).pop(cat),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _selectedCategory = picked;
        _step2CategoryError = null;
        _isDirty = true;
      });
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (!_validateStep1()) {
      setState(() => _currentStep = 0);
      return;
    }
    if (!_validateStep2()) {
      setState(() => _currentStep = 1);
      return;
    }

    final repo = _sellerRepo;
    if (repo == null) {
      setState(() {
        _submitErrorMessage = 'Không thể kết nối dịch vụ đăng tin.';
      });
      return;
    }

    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();
    final area = _areaController.text.trim();
    final priceVnd = _parsePriceVnd() ?? 0;
    final categoryId = _selectedCategory!.id;
    final negotiable = _isFree ? false : _negotiable;
    final imageIds = _images
        .where((img) => img.isUploaded)
        .map((img) => img.fileId!)
        .toList(growable: false);

    setState(() {
      _isSubmitting = true;
      _submitErrorMessage = null;
    });

    try {
      if (widget.isEditing) {
        final imagesChanged = !_stringListsEqual(
          imageIds,
          _initialExistingFileIds,
        );
        final updated = await repo.updateProduct(
          widget.productId!.trim(),
          ProductUpdatePayload(
            title: title,
            description: description,
            priceVnd: priceVnd,
            categoryId: categoryId,
            condition: _selectedCondition,
            area: area,
            negotiable: negotiable,
            imageIds: imagesChanged ? imageIds : null,
          ),
        );
        if (!mounted) return;
        setState(() {
          _isSubmitting = false;
          _isDirty = false;
          _allowPop = true;
        });
        showAppSnackBar(
          context,
          'Đã cập nhật tin đăng thành công.',
          type: AppSnackBarType.success,
        );
        if (context.canPop()) {
          context.pop(updated);
        } else {
          context.go(AppRoutes.productDetailPath(updated.id));
        }
      } else {
        final created = await repo.createProduct(
          ProductCreatePayload(
            title: title,
            description: description,
            priceVnd: priceVnd,
            categoryId: categoryId,
            condition: _selectedCondition,
            area: area,
            negotiable: negotiable,
            imageIds: imageIds,
          ),
        );
        if (!mounted) return;
        setState(() {
          _isSubmitting = false;
          _isDirty = false;
          _createdResult = created;
        });
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitErrorMessage = error.toUserMessage();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitErrorMessage =
            'Không thể lưu tin đăng lúc này. Vui lòng thử lại.';
      });
    }
  }

  void _resetWizardForNewPost() {
    setState(() {
      _createdResult = null;
      _currentStep = 0;
      _images.clear();
      _initialExistingFileIds = const <String>[];
      _titleController.clear();
      _priceController.clear();
      _areaController.clear();
      _descriptionController.clear();
      _selectedCategory = null;
      _selectedCondition = 'GOOD';
      _isFree = false;
      _negotiable = false;
      _isDirty = false;
      _step1Error = null;
      _step2TitleError = null;
      _step2CategoryError = null;
      _step2PriceError = null;
      _step2AreaError = null;
      _step2DescriptionError = null;
      _submitErrorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isEditing ? 'Chỉnh sửa tin đăng' : 'Đăng tin mới';

    return PopScope(
      canPop: _allowPop || !_isDirty || _createdResult != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _requestExit();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Quay lại',
            onPressed: _createdResult != null
                ? () => context.go(AppRoutes.home)
                : _goPreviousStep,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(title),
        ),
        body: _buildBody(),
        bottomNavigationBar: _shouldShowBottomBar ? _buildBottomBar() : null,
      ),
    );
  }

  bool get _shouldShowBottomBar =>
      !_isInitializing &&
      _initErrorMessage == null &&
      !_editBlocked &&
      _createdResult == null;

  Widget _buildBody() {
    if (_isInitializing) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (_initErrorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ErrorBanner(
            message: _initErrorMessage!,
            onRetry: _bootstrap,
          ),
        ),
      );
    }

    if (_editBlocked) {
      return EmptyStateView(
        icon: Icons.lock_outline_rounded,
        title: 'Không thể chỉnh sửa tin đăng này',
        description:
            'Tin đã bán, bị gỡ hoặc đã xóa sẽ không thể cập nhật nội dung.',
        actionLabel: 'Quay lại quản lý tin',
        onAction: () => context.go(AppRoutes.myProducts),
      );
    }

    if (_createdResult != null) {
      return _PostSuccessView(
        result: _createdResult!,
        onViewProduct: () {
          final id = _createdResult!.id;
          _resetWizardForNewPost();
          context.push(AppRoutes.productDetailPath(id));
        },
        onManageProducts: () {
          _resetWizardForNewPost();
          context.push(AppRoutes.myProducts);
        },
        onPostAnother: _resetWizardForNewPost,
      );
    }

    return Column(
      children: <Widget>[
        _WizardProgressHeader(
          currentStep: _currentStep,
          onTapStep: (step) {
            if (step < _currentStep) {
              setState(() => _currentStep = step);
            } else if (step == 1 && _currentStep == 0 && _validateStep1()) {
              setState(() => _currentStep = 1);
            } else if (step == 2 && _validateStep1() && _validateStep2()) {
              setState(() => _currentStep = 2);
            }
          },
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: switch (_currentStep) {
              0 => _buildStep1Images(),
              1 => _buildStep2Info(),
              _ => _buildStep3Review(),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStep1Images() {
    final textTheme = Theme.of(context).textTheme;
    final canAddMore = _images.length < _maxImages;

    return ListView(
      key: const ValueKey<String>('wizard_step_1'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: <Widget>[
        Text(
          'Ảnh sản phẩm (${_images.length}/$_maxImages)',
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Chụp đủ sáng, thấy rõ vết xước. Ảnh đầu tiên sẽ là ảnh bìa của tin đăng (tối đa 5 MB/ảnh).',
          style: textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
            height: 1.4,
          ),
        ),
        if (_isDemoMode && canAddMore) ...<Widget>[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _addDemoSampleImage,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 44),
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                backgroundColor: AppColors.primaryContainer,
              ),
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Dùng ảnh minh họa nhanh'),
            ),
          ),
        ],
        if (_step1Error != null) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.dangerContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.danger,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _step1Error!,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _images.length + (canAddMore ? 1 : 0),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.92,
          ),
          itemBuilder: (context, index) {
            if (index == _images.length) {
              return _AddImageDashedSlot(onTap: _showImageSourceSheet);
            }
            final draft = _images[index];
            return _DraftImageTile(
              draft: draft,
              isCover: index == 0,
              onRemove: () => _removeImage(draft),
              onRetry: draft.errorMessage != null
                  ? () => _uploadDraftImage(draft)
                  : null,
              onSetCover: index > 0 && draft.isUploaded
                  ? () => _setAsCover(draft)
                  : null,
            );
          },
        ),
        if (_images.length > 1) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            'Mẹo: Chạm nút ngôi sao trên ảnh bất kỳ để đặt làm ảnh bìa.',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStep2Info() {
    final textTheme = Theme.of(context).textTheme;
    final selectedConditionOption = ProductConditionOption.byValue(
      _selectedCondition,
    );
    final parsedPrice = _parsePriceVnd();

    return ListView(
      key: const ValueKey<String>('wizard_step_2'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: <Widget>[
        AppTextField(
          controller: _titleController,
          label: 'Tiêu đề tin đăng *',
          hintText: 'Ví dụ: Giáo trình Giải tích 1 còn mới',
          maxLength: 100,
          showCounter: true,
          errorText: _step2TitleError,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_step2TitleError != null) {
              setState(() => _step2TitleError = null);
            }
          },
        ),
        const SizedBox(height: 16),
        Text(
          'Danh mục *',
          style: textTheme.labelMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          button: true,
          label: 'Chọn danh mục sản phẩm',
          child: InkWell(
            onTap: _openCategorySheet,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _step2CategoryError != null
                      ? AppColors.danger
                      : AppColors.border,
                  width: _step2CategoryError != null ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    _selectedCategory?.icon ?? Icons.category_outlined,
                    size: 20,
                    color: _selectedCategory != null
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _selectedCategory?.name ?? 'Chọn danh mục sản phẩm',
                      style: textTheme.bodyLarge?.copyWith(
                        color: _selectedCategory != null
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  if (_isLoadingCategories)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  else
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.textSecondary,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_step2CategoryError != null) ...<Widget>[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              _step2CategoryError!,
              style: textTheme.labelSmall?.copyWith(color: AppColors.danger),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text(
          'Tình trạng sản phẩm *',
          style: textTheme.labelMedium?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ProductConditionOption.all.map((option) {
            final selected = _selectedCondition == option.value;
            return ChoiceChip(
              label: Text(option.label),
              selected: selected,
              selectedColor: AppColors.primaryContainer,
              checkmarkColor: AppColors.primary,
              side: BorderSide(
                color: selected ? AppColors.primary : AppColors.border,
              ),
              labelStyle: TextStyle(
                color: selected ? AppColors.primary : AppColors.textPrimary,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
              onSelected: (_) {
                setState(() {
                  _selectedCondition = option.value;
                  _isDirty = true;
                });
              },
            );
          }).toList(growable: false),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.primaryContainer.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${selectedConditionOption.label}: ${selectedConditionOption.description}',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Card(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                value: _isFree,
                activeThumbColor: AppColors.primary,
                title: const Text(
                  'Cho tặng (0 đ)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Bật nếu bạn muốn tặng miễn phí cho bạn học'),
                onChanged: (value) {
                  setState(() {
                    _isFree = value;
                    if (value) {
                      _priceController.text = '0';
                      _negotiable = false;
                      _step2PriceError = null;
                    } else if (_priceController.text.trim() == '0') {
                      _priceController.clear();
                    }
                    _isDirty = true;
                  });
                },
              ),
              const Divider(height: 1),
              SwitchListTile(
                value: _isFree ? false : _negotiable,
                activeThumbColor: AppColors.primary,
                title: const Text(
                  'Cho phép thương lượng',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Người mua có thể trao đổi lại mức giá'),
                onChanged: _isFree
                    ? null
                    : (value) {
                        setState(() {
                          _negotiable = value;
                          _isDirty = true;
                        });
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppTextField(
          controller: _priceController,
          label: 'Giá bán (VND) *',
          hintText: 'Ví dụ: 150000',
          enabled: !_isFree,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(9),
          ],
          prefixIcon: const Icon(Icons.payments_outlined),
          helperText: _isFree
              ? 'Sản phẩm sẽ hiển thị nhãn "Cho tặng".'
              : (parsedPrice != null && parsedPrice > 0
                    ? 'Hiển thị: ${formatVndPrice(parsedPrice)}'
                    : 'Nhập số tiền từ 0 đến 100.000.000 đ.'),
          errorText: _step2PriceError,
          onChanged: (_) {
            if (_step2PriceError != null) {
              setState(() => _step2PriceError = null);
            }
          },
        ),
        const SizedBox(height: 16),
        AppTextField(
          controller: _areaController,
          label: 'Khu vực chung *',
          hintText: 'Ví dụ: Ký túc xá khu B, Thủ Đức',
          maxLength: 60,
          showCounter: true,
          prefixIcon: const Icon(Icons.location_on_outlined),
          helperText: 'Chỉ ghi khu vực chung, không ghi địa chỉ nhà.',
          errorText: _step2AreaError,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            if (_step2AreaError != null) {
              setState(() => _step2AreaError = null);
            }
          },
        ),
        const SizedBox(height: 16),
        AppTextField(
          controller: _descriptionController,
          label: 'Mô tả chi tiết *',
          hintText: 'Nêu rõ tình trạng sử dụng, phụ kiện đi kèm, lưu ý nếu có...',
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
          showCounter: true,
          errorText: _step2DescriptionError,
          onChanged: (_) {
            if (_step2DescriptionError != null) {
              setState(() => _step2DescriptionError = null);
            }
          },
        ),
      ],
    );
  }

  Widget _buildStep3Review() {
    final textTheme = Theme.of(context).textTheme;
    final title = _titleController.text.trim();
    final area = _areaController.text.trim();
    final description = _descriptionController.text.trim();
    final priceVnd = _parsePriceVnd() ?? 0;
    final cover = _images.isNotEmpty ? _images.first : null;
    final conditionOption = ProductConditionOption.byValue(_selectedCondition);

    return ListView(
      key: const ValueKey<String>('wizard_step_3'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: <Widget>[
        Text(
          'Xem trước thẻ tin đăng',
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Đây là cách món đồ của bạn sẽ hiển thị trên trang chủ.',
          style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Center(
          child: SizedBox(
            width: 210,
            child: Stack(
              children: <Widget>[
                ProductCard(
                  title: title.isEmpty ? 'Tiêu đề sản phẩm' : title,
                  priceVnd: priceVnd,
                  condition: _selectedCondition,
                  area: area,
                  imageUrl: cover?.remoteUrl,
                ),
                if (cover != null &&
                    cover.remoteUrl == null &&
                    cover.localBytes != null)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: IgnorePointer(
                      child: AspectRatio(
                        aspectRatio: 4 / 5,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            cover.localBytes!,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_images.isNotEmpty) ...<Widget>[
          Text(
            'Ảnh đính kèm (${_images.length})',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _images.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final img = _images[index];
                return ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: _buildImagePreviewContent(img),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Tóm tắt thông tin',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                _SummaryRow(label: 'Tiêu đề', value: title),
                _SummaryRow(
                  label: 'Danh mục',
                  value: _selectedCategory?.name ?? 'Chưa chọn',
                ),
                _SummaryRow(
                  label: 'Tình trạng',
                  valueWidget: ConditionChip(
                    condition: conditionOption.value,
                    compact: true,
                  ),
                ),
                _SummaryRow(
                  label: 'Giá',
                  value: _isFree
                      ? 'Cho tặng (0 đ)'
                      : '${formatVndPrice(priceVnd)}${_negotiable ? ' · Thương lượng được' : ''}',
                ),
                _SummaryRow(label: 'Khu vực', value: area),
                const Divider(height: 20),
                Text(
                  'Mô tả chi tiết',
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
              ],
            ),
          ),
        ),
        if (_submitErrorMessage != null) ...<Widget>[
          const SizedBox(height: 14),
          ErrorBanner(
            message: _submitErrorMessage!,
            onRetry: _submit,
          ),
        ],
      ],
    );
  }

  Widget _buildBottomBar() {
    final isLastStep = _currentStep == 2;
    final primaryLabel = isLastStep
        ? (widget.isEditing ? 'Lưu thay đổi' : 'Đăng tin ngay')
        : 'Tiếp tục';

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: <Widget>[
              if (_currentStep > 0) ...<Widget>[
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton(
                      onPressed: _isSubmitting ? null : _goPreviousStep,
                      child: const Text('Quay lại'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: _isSubmitting
                        ? null
                        : (isLastStep ? _submit : _goNextStep),
                    style: isLastStep
                        ? FilledButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.onAccent,
                            disabledBackgroundColor: AppColors.accent
                                .withValues(alpha: 0.55),
                          )
                        : null,
                    child: _isSubmitting
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: isLastStep
                                      ? AppColors.onAccent
                                      : AppColors.surface,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Text('Đang lưu...'),
                            ],
                          )
                        : Text(primaryLabel),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImagePreviewContent(_DraftImage draft) {
    if (draft.localBytes != null) {
      return Image.memory(
        draft.localBytes!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const _ImageFallbackBox(),
      );
    }
    final resolved = AppConfig.resolveImageUrl(draft.remoteUrl);
    if (resolved != null) {
      return Image.network(
        resolved,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const _ImageFallbackBox(),
      );
    }
    return const _ImageFallbackBox();
  }
}

class _WizardProgressHeader extends StatelessWidget {
  const _WizardProgressHeader({
    required this.currentStep,
    required this.onTapStep,
  });

  final int currentStep;
  final ValueChanged<int> onTapStep;

  @override
  Widget build(BuildContext context) {
    const labels = <String>['1. Ảnh', '2. Thông tin', '3. Xem lại'];

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: List<Widget>.generate(labels.length, (index) {
          final isActive = index == currentStep;
          final isCompleted = index < currentStep;

          return Expanded(
            child: InkWell(
              onTap: () => onTapStep(index),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: isActive || isCompleted
                            ? AppColors.primary
                            : AppColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      labels[index],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isActive || isCompleted
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isActive
                            ? AppColors.primary
                            : isCompleted
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _AddImageDashedSlot extends StatelessWidget {
  const _AddImageDashedSlot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Thêm ảnh sản phẩm',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: AppColors.primary,
            borderRadius: 14,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  Icons.add_a_photo_outlined,
                  color: AppColors.primary,
                  size: 26,
                ),
                SizedBox(height: 6),
                Text(
                  'Thêm ảnh',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DraftImageTile extends StatelessWidget {
  const _DraftImageTile({
    required this.draft,
    required this.isCover,
    required this.onRemove,
    this.onRetry,
    this.onSetCover,
  });

  final _DraftImage draft;
  final bool isCover;
  final VoidCallback onRemove;
  final VoidCallback? onRetry;
  final VoidCallback? onSetCover;

  @override
  Widget build(BuildContext context) {
    final hasError = draft.errorMessage != null;
    final resolvedUrl = AppConfig.resolveImageUrl(draft.remoteUrl);

    Widget imageWidget;
    if (draft.localBytes != null) {
      imageWidget = Image.memory(
        draft.localBytes!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const _ImageFallbackBox(),
      );
    } else if (resolvedUrl != null) {
      imageWidget = Image.network(
        resolvedUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const _ImageFallbackBox(),
      );
    } else {
      imageWidget = const _ImageFallbackBox();
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasError
              ? AppColors.danger
              : isCover
              ? AppColors.primary
              : AppColors.border,
          width: hasError || isCover ? 2 : 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            imageWidget,
            if (draft.isUploading)
              ColoredBox(
                color: AppColors.textPrimary.withValues(alpha: 0.45),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          value: draft.uploadProgress > 0
                              ? draft.uploadProgress
                              : null,
                          color: AppColors.surface,
                        ),
                      ),
                      if (draft.uploadProgress > 0) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          '${(draft.uploadProgress * 100).round()}%',
                          style: const TextStyle(
                            color: AppColors.surface,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (hasError)
              ColoredBox(
                color: AppColors.dangerContainer.withValues(alpha: 0.9),
                child: InkWell(
                  onTap: onRetry,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.danger,
                          size: 20,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          draft.errorMessage!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (isCover && !hasError)
              Positioned(
                left: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Ảnh bìa',
                    style: TextStyle(
                      color: AppColors.surface,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (onSetCover != null && !hasError && !draft.isUploading)
              Positioned(
                left: 2,
                bottom: 2,
                child: Tooltip(
                  message: 'Đặt làm ảnh bìa',
                  child: InkWell(
                    onTap: onSetCover,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.star_outline_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 2,
              right: 2,
              child: Tooltip(
                message: 'Xóa ảnh',
                child: InkWell(
                  onTap: onRemove,
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary.withValues(alpha: 0.72),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 15,
                      color: AppColors.surface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageFallbackBox extends StatelessWidget {
  const _ImageFallbackBox();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.skeleton,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          color: AppColors.textSecondary,
          size: 28,
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    this.value,
    this.valueWidget,
  });

  final String label;
  final String? value;
  final Widget? valueWidget;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: valueWidget != null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: valueWidget!,
                  )
                : Text(
                    value ?? '',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PostSuccessView extends StatelessWidget {
  const _PostSuccessView({
    required this.result,
    required this.onViewProduct,
    required this.onManageProducts,
    required this.onPostAnother,
  });

  final ProductWriteResult result;
  final VoidCallback onViewProduct;
  final VoidCallback onManageProducts;
  final VoidCallback onPostAnother;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 84,
              height: 84,
              decoration: const BoxDecoration(
                color: AppColors.successContainer,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                size: 48,
                color: AppColors.success,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Đăng tin thành công!',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '"${result.title}" đã sẵn sàng trên chợ để mọi người tìm thấy.',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: onViewProduct,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Xem tin vừa đăng'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton.icon(
                onPressed: onManageProducts,
                icon: const Icon(Icons.inventory_2_outlined),
                label: const Text('Quản lý tin của tôi'),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onPostAnother,
              child: const Text('Đăng thêm tin khác'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({
    required this.color,
    this.borderRadius = 12,
  });

  final Color color;
  final double borderRadius;
  static const double _strokeWidth = 1.5;
  static const double _dashWidth = 6;
  static const double _dashGap = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = _strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(borderRadius),
    );
    final path = Path()..addRRect(rrect);

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + _dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += _dashWidth + _dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.borderRadius != borderRadius;
  }
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

T? _tryRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}
