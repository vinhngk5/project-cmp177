import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money_format.dart';
import '../../../core/widgets/condition_chip.dart';
import '../models/product_models.dart';

/// Kết quả người dùng chọn khi nhấn "Áp dụng" hoặc "Xóa lọc" trong bottom sheet.
class FilterSheetResult {
  const FilterSheetResult({
    required this.filter,
    this.didSelectHistoryQuery = false,
  });

  final ProductFilter filter;
  final bool didSelectHistoryQuery;
}

/// Bottom sheet bộ lọc tìm kiếm và lịch sử từ khóa gần đây.
class FilterBottomSheet extends StatefulWidget {
  const FilterBottomSheet({
    super.key,
    required this.initialFilter,
    required this.categories,
    this.recentSearches = const <String>[],
    this.onRemoveRecentSearch,
    this.onApply,
  });

  final ProductFilter initialFilter;
  final List<CategoryItem> categories;
  final List<String> recentSearches;
  final Future<List<String>> Function(String query)? onRemoveRecentSearch;
  final ValueChanged<FilterSheetResult>? onApply;

  /// Hiển thị bottom sheet bộ lọc và trả về kết quả khi người dùng xác nhận.
  static Future<FilterSheetResult?> show(
    BuildContext context, {
    required ProductFilter initialFilter,
    required List<CategoryItem> categories,
    List<String> recentSearches = const <String>[],
    Future<List<String>> Function(String query)? onRemoveRecentSearch,
  }) {
    return showModalBottomSheet<FilterSheetResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => FilterBottomSheet(
        initialFilter: initialFilter,
        categories: categories,
        recentSearches: recentSearches,
        onRemoveRecentSearch: onRemoveRecentSearch,
      ),
    );
  }

  @override
  State<FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends State<FilterBottomSheet> {
  static const double _sliderMax = 5000000;
  static const int _sliderDivisions = 100;

  late String _query;
  late String? _categoryId;
  late String? _condition;
  late TextEditingController _minPriceController;
  late TextEditingController _maxPriceController;
  late RangeValues _sliderValues;
  late List<String> _recentSearches;
  bool _showManualPrice = false;
  bool _didSelectHistory = false;
  String? _priceError;

  @override
  void initState() {
    super.initState();
    _query = widget.initialFilter.query;
    _categoryId = widget.initialFilter.categoryId;
    _condition = widget.initialFilter.condition;
    _recentSearches = List<String>.from(widget.recentSearches);

    final initialMin = widget.initialFilter.minPrice;
    final initialMax = widget.initialFilter.maxPrice;

    _minPriceController = TextEditingController(
      text: initialMin != null ? initialMin.toString() : '',
    );
    _maxPriceController = TextEditingController(
      text: initialMax != null ? initialMax.toString() : '',
    );

    final sliderStart = (initialMin ?? 0).toDouble().clamp(0.0, _sliderMax);
    final sliderEnd = (initialMax ?? _sliderMax.toInt()).toDouble().clamp(
      sliderStart,
      _sliderMax,
    );
    _sliderValues = RangeValues(sliderStart, sliderEnd);

    _showManualPrice =
        (initialMin != null && initialMin > _sliderMax.toInt()) ||
        (initialMax != null && initialMax > _sliderMax.toInt());
  }

  @override
  void dispose() {
    _minPriceController.dispose();
    _maxPriceController.dispose();
    super.dispose();
  }

  int? _parsePriceInput(TextEditingController controller) {
    final digits = controller.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return int.tryParse(digits);
  }

  void _syncSliderFromInputs() {
    final minVal = _parsePriceInput(_minPriceController);
    final maxVal = _parsePriceInput(_maxPriceController);
    setState(() {
      _priceError = _validatePrices(minVal, maxVal);
      final start = (minVal ?? 0).toDouble().clamp(0.0, _sliderMax);
      final end = (maxVal ?? _sliderMax.toInt()).toDouble().clamp(
        start,
        _sliderMax,
      );
      _sliderValues = RangeValues(start, end);
    });
  }

  void _onSliderChanged(RangeValues values) {
    final minRounded = (values.start / 50000).round() * 50000;
    final maxRounded = (values.end / 50000).round() * 50000;
    final currentMax = _parsePriceInput(_maxPriceController);
    final preserveManualMax =
        currentMax != null &&
        currentMax > _sliderMax.toInt() &&
        values.end == _sliderValues.end &&
        values.end >= _sliderMax;
    final currentMin = _parsePriceInput(_minPriceController);
    final preserveManualMin =
        currentMin != null &&
        currentMin > _sliderMax.toInt() &&
        values.start == _sliderValues.start &&
        values.start >= _sliderMax;

    setState(() {
      _sliderValues = RangeValues(
        minRounded.toDouble().clamp(0.0, _sliderMax),
        maxRounded.toDouble().clamp(minRounded.toDouble(), _sliderMax),
      );
      if (!preserveManualMin) {
        _minPriceController.text = minRounded > 0 ? minRounded.toString() : '';
      }
      if (!preserveManualMax) {
        _maxPriceController.text = maxRounded < _sliderMax.toInt()
            ? maxRounded.toString()
            : '';
      }
      _priceError = _validatePrices(
        _parsePriceInput(_minPriceController),
        _parsePriceInput(_maxPriceController),
      );
    });
  }

  String? _validatePrices(int? minPrice, int? maxPrice) {
    if (minPrice != null && minPrice > ProductFilter.maxPriceLimitVnd) {
      return 'Giá tối thiểu tối đa 100.000.000 đ.';
    }
    if (maxPrice != null && maxPrice > ProductFilter.maxPriceLimitVnd) {
      return 'Giá tối đa không vượt quá 100.000.000 đ.';
    }
    if (minPrice != null && maxPrice != null && minPrice > maxPrice) {
      return 'Giá tối thiểu không được lớn hơn giá tối đa.';
    }
    return null;
  }

  String _formatPriceRangeSummary() {
    final minVal = _parsePriceInput(_minPriceController);
    final maxVal = _parsePriceInput(_maxPriceController);
    if (minVal == null && maxVal == null) {
      return 'Mọi mức giá';
    }
    if (minVal != null && maxVal == null) {
      return 'Từ ${formatVndPrice(minVal)} trở lên';
    }
    if (minVal == null && maxVal != null) {
      return 'Đến ${formatVndPrice(maxVal)}';
    }
    return '${formatVndPrice(minVal!)} – ${formatVndPrice(maxVal!)}';
  }

  Future<void> _handleRemoveHistory(String term) async {
    setState(() {
      _recentSearches.removeWhere(
        (item) => item.toLowerCase() == term.toLowerCase(),
      );
    });
    if (widget.onRemoveRecentSearch != null) {
      final updated = await widget.onRemoveRecentSearch!(term);
      if (mounted) {
        setState(() {
          _recentSearches = List<String>.from(updated);
        });
      }
    }
  }

  void _handleClearAll() {
    setState(() {
      _query = widget.initialFilter.query;
      _categoryId = null;
      _condition = null;
      _minPriceController.clear();
      _maxPriceController.clear();
      _sliderValues = const RangeValues(0, _sliderMax);
      _priceError = null;
      _didSelectHistory = false;
    });
  }

  void _handleApply() {
    final minPrice = _parsePriceInput(_minPriceController);
    final maxPrice = _parsePriceInput(_maxPriceController);
    final validationError = _validatePrices(minPrice, maxPrice);
    if (validationError != null) {
      setState(() => _priceError = validationError);
      return;
    }

    final resultFilter = ProductFilter(
      query: _query,
      categoryId: _categoryId,
      condition: _condition,
      minPrice: minPrice,
      maxPrice: maxPrice,
      sort: widget.initialFilter.sort,
    );
    final result = FilterSheetResult(
      filter: resultFilter,
      didSelectHistoryQuery: _didSelectHistory,
    );
    widget.onApply?.call(result);
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final viewInsetsBottom = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Bộ lọc tìm kiếm',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng bộ lọc',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (_recentSearches.isNotEmpty) ...<Widget>[
                      Text(
                        'Tìm kiếm gần đây',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _recentSearches.map((term) {
                          final isSelected =
                              _query.trim().toLowerCase() ==
                              term.trim().toLowerCase();
                          return InputChip(
                            label: Text(
                              term,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: isSelected,
                            selectedColor: AppColors.primaryContainer,
                            backgroundColor: AppColors.background,
                            side: BorderSide(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                            labelStyle: textTheme.labelMedium?.copyWith(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                            ),
                            deleteIcon: const Icon(
                              Icons.close_rounded,
                              size: 16,
                              semanticLabel: 'Xóa từ khóa',
                            ),
                            deleteIconColor: AppColors.textSecondary,
                            onDeleted: () => _handleRemoveHistory(term),
                            onPressed: () {
                              setState(() {
                                if (isSelected) {
                                  _query = '';
                                  _didSelectHistory = false;
                                } else {
                                  _query = term;
                                  _didSelectHistory = true;
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 20),
                    ],
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Khoảng giá',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            _formatPriceRangeSummary(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: textTheme.labelMedium?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: AppColors.primary,
                        inactiveTrackColor: AppColors.primaryContainer,
                        thumbColor: AppColors.primary,
                        overlayColor: AppColors.primary.withValues(alpha: 0.14),
                      ),
                      child: RangeSlider(
                        values: _sliderValues,
                        min: 0,
                        max: _sliderMax,
                        divisions: _sliderDivisions,
                        labels: RangeLabels(
                          formatVndPrice(_sliderValues.start.round()),
                          _sliderValues.end >= _sliderMax
                              ? '5.000.000 đ+'
                              : formatVndPrice(_sliderValues.end.round()),
                        ),
                        onChanged: _onSliderChanged,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          '0 đ',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          '5.000.000 đ',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          setState(() => _showManualPrice = !_showManualPrice);
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size(48, 48),
                        ),
                        icon: Icon(
                          _showManualPrice
                              ? Icons.expand_less_rounded
                              : Icons.tune_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _showManualPrice
                              ? 'Ẩn nhập giá thủ công'
                              : 'Nhập khoảng giá tùy chỉnh (tối đa 100tr)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (_showManualPrice) ...<Widget>[
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _minPriceController,
                              keyboardType: TextInputType.number,
                              inputFormatters: <TextInputFormatter>[
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Giá từ (đ)',
                                hintText: '0',
                              ),
                              onChanged: (_) => _syncSliderFromInputs(),
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10),
                            child: Text('–'),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _maxPriceController,
                              keyboardType: TextInputType.number,
                              inputFormatters: <TextInputFormatter>[
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Giá đến (đ)',
                                hintText: '100000000',
                              ),
                              onChanged: (_) => _syncSliderFromInputs(),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_priceError != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        _priceError!,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      'Tình trạng sản phẩm',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ProductFilter.conditionValues.map((code) {
                        final isSelected = _condition == code;
                        return ChoiceChip(
                          label: Text(labelForCondition(code)),
                          selected: isSelected,
                          selectedColor: AppColors.primaryContainer,
                          backgroundColor: AppColors.surface,
                          side: BorderSide(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.border,
                          ),
                          labelStyle: textTheme.labelMedium?.copyWith(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textPrimary,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                          onSelected: (selected) {
                            setState(() {
                              _condition = selected ? code : null;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    if (widget.categories.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 20),
                      Text(
                        'Danh mục',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: widget.categories.map((cat) {
                          final isSelected = _categoryId == cat.id;
                          return ChoiceChip(
                            avatar: Icon(
                              cat.icon,
                              size: 16,
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                            ),
                            label: Text(cat.name),
                            selected: isSelected,
                            selectedColor: AppColors.primaryContainer,
                            backgroundColor: AppColors.surface,
                            side: BorderSide(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                            labelStyle: textTheme.labelMedium?.copyWith(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                            onSelected: (selected) {
                              setState(() {
                                _categoryId = selected ? cat.id : null;
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: <Widget>[
                    TextButton(
                      onPressed: _handleClearAll,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(88, 52),
                        foregroundColor: AppColors.textSecondary,
                      ),
                      child: const Text('Xóa lọc'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _handleApply,
                          child: const Text('Áp dụng'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
