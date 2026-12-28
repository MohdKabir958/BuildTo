import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../api/supplier_v21_api.dart';

import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';
import 'catalog_search_sheet.dart';
import 'supplier_photo_picker_activity.dart';
import 'supplier_exact_product_picker.dart';

const fallbackSellingUnits = [
  CatalogUnit('BAG', 'Bag'),
  CatalogUnit('KG', 'Kg'),
  CatalogUnit('PIECE', 'Piece'),
  CatalogUnit('TONNE', 'Tonne'),
  CatalogUnit('BOX', 'Box'),
  CatalogUnit('BUNDLE', 'Bundle'),
  CatalogUnit('METER', 'Meter'),
  CatalogUnit('SQM', 'Square meter'),
  CatalogUnit('CUM', 'Cubic meter'),
  CatalogUnit('LITRE', 'Litre'),
];

/// Supplier product form. The server controls publication and approval.
/// Product and selling unit are chosen only when adding a product.
class SupplierListingEditor extends StatefulWidget {
  const SupplierListingEditor({
    super.key,
    required this.repository,
    required this.supplierId,
    required this.masters,
    this.original,
  });
  final SupplierCatalogRepository repository;
  final String supplierId;
  final CatalogMasters masters;
  final CatalogListing? original;
  @override
  State<SupplierListingEditor> createState() => _SupplierListingEditorState();
}

class _SupplierListingEditorState extends State<SupplierListingEditor> {
  final form = GlobalKey<FormState>();
  final scroll = ScrollController();
  CatalogListingInput? confirmedInput;
  bool closing = false;
  late final sku = TextEditingController(text: widget.original?.sku ?? '');
  late final pack = TextEditingController(
    text: widget.original?.packSize ?? '1',
  );
  late final minimum = TextEditingController(
    text: widget.original?.minOrderQty ?? '1',
  );
  late final step = TextEditingController(
    text: widget.original?.stepQty ?? '1',
  );
  late final maximum = TextEditingController(
    text: widget.original?.maxOrderQty ?? '',
  );
  late final price = TextEditingController(
    text: widget.original?.unitPrice ?? '',
  );
  late final mrp = TextEditingController(
    text: widget.original?.mrpPaise == null
        ? ''
        : catalogRupeesFromPaise(widget.original!.mrpPaise!),
  );
  late final taxBps = TextEditingController(
    text: catalogPercentFromBps(widget.original?.taxRateBps ?? 1800),
  );
  late final productName = TextEditingController();
  final description = TextEditingController();
  final specificationValues = <String, String>{};

  CatalogCategory? get selectedCategory => widget.masters.categories
      .where((category) => category.id == categoryId)
      .firstOrNull;

  List<CatalogAttributeDefinition>? get definitions =>
      selectedCategory?.attributeDefinitions;

  bool get newProductDetails =>
      widget.original == null && selectedProduct == null && definitions != null;

  Map<String, Object?> proposalSpecifications() {
    final values = <String, Object?>{};
    for (final definition in definitions ?? <CatalogAttributeDefinition>[]) {
      final value = definition.parse(specificationValues[definition.key]);
      if (value != null) values[definition.key] = value;
    }
    return values;
  }

  String? categoryId, unit, error, uploadedImageUrl;
  Uint8List? photoBytes;
  CatalogProduct? selectedProduct;
  int? remainingSlots;
  bool capacityLoading = false;
  int capacityGeneration = 0;
  String? get targetProductId =>
      widget.original?.productId ?? selectedProduct?.id;
  late bool inclusive = widget.original?.taxInclusive ?? true;
  bool busy = false, uncertain = false;
  bool retryAllowed = false;
  // A single immutable key is retained for the entire create intent, including
  // uncertain timeouts; never replay with a fresh key.
  String intent = _uuidIntent();

  static String _uuidIntent() {
    // Unique per intent, from cryptographic random source; no network call.
    final bytes = List<int>.generate(16, (_) => 0);
    final secure = _secureRandom();
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = secure.nextInt(256);
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static Random _secureRandom() => Random.secure();

  @override
  void initState() {
    super.initState();
    unit = widget.original?.unitCode;
    unawaited(refreshCapacity());
  }

  Future<void> refreshCapacity() async {
    final request = ++capacityGeneration;
    final id = targetProductId;
    setState(() {
      remainingSlots = null;
      capacityLoading = id != null;
    });
    if (id == null) return;
    try {
      final slots =
          await widget.repository.photoCapacity(widget.supplierId, id);
      if (mounted && request == capacityGeneration && id == targetProductId) {
        setState(() => remainingSlots = slots);
      }
    } catch (_) {
      // Older APIs may not expose capacity. The server still checks on save.
    } finally {
      if (mounted && request == capacityGeneration) {
        setState(() => capacityLoading = false);
      }
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    for (final c in [
      sku,
      productName,
      description,
      pack,
      minimum,
      step,
      maximum,
      price,
      mrp,
      taxBps,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _quantity(String? text) {
    try {
      catalogQty((text ?? '').trim());
      return null;
    } on FormatException {
      return 'Use a positive decimal (up to 3 places).';
    }
  }

  String? _price(String? text) {
    try {
      catalogPrice((text ?? '').trim());
      return null;
    } on FormatException {
      return 'Enter the price, such as 315 or 315.50.';
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? Function(String?)? validator,
    TextInputType? type,
    bool optional = false,
    int maxLines = 1,
    TextStyle? style,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 13),
        child: TextFormField(
          key: ValueKey('catalog-field-$label'),
          controller: controller,
          enabled: !busy && !uncertain,
          maxLines: maxLines,
          style: style,
          keyboardType:
              type ?? const TextInputType.numberWithOptions(decimal: true),
          autocorrect: false,
          decoration: InputDecoration(
            labelText: label,
            alignLabelWithHint: true,
            helperText: optional ? 'Optional' : null,
          ),
          validator: validator,
        ),
      );

  List<CatalogUnit> get sellingUnits {
    final category =
        widget.masters.categories.where((x) => x.id == categoryId).firstOrNull;
    final allowed = category?.allowedUnitCodes ?? const <String>[];
    return widget.masters.units
        .where((x) => allowed.isEmpty || allowed.contains(x.code))
        .toList();
  }

  Future<void> _chooseProduct() async {
    if (busy || categoryId == null) return;
    final result = await showModalBottomSheet<CatalogProduct>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
          heightFactor: .9,
          child: SupplierExactProductPicker(
              repository: widget.repository, categoryId: categoryId!)),
    );
    if (!mounted || result == null) return;
    setState(() {
      selectedProduct = result;
      specificationValues.clear();
      categoryId = result.categoryId;
      productName.clear();
      if (!sellingUnits.any((x) => x.code == unit)) unit = null;
      error = null;
    });
    unawaited(refreshCapacity());
  }

  Future<void> _chooseCategory() async {
    if (busy) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CatalogSearchSheet(
        title: 'Select product category',
        selected: categoryId,
        options: [
          for (final category in widget.masters.categories)
            CatalogSearchOption(category.id,
                catalogCategoryLabel(category, widget.masters.categories)),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      if (categoryId != chosen) {
        selectedProduct = null;
        specificationValues.clear();
        categoryId = chosen;
        if (!sellingUnits.any((x) => x.code == unit)) unit = null;
      }
      error = null;
    });
    unawaited(refreshCapacity());
  }

  Future<void> _chooseUnit() async {
    if (busy) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CatalogSearchSheet(
        title: 'How do you sell this product?',
        selected: unit,
        options: [
          for (final sellingUnit in sellingUnits)
            CatalogSearchOption(sellingUnit.code, sellingUnit.name),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      unit = chosen;
      error = null;
    });
  }

  Widget _specificationField(CatalogAttributeDefinition definition) {
    final title = [
      definition.label,
      if (definition.unitLabel != null) '(${definition.unitLabel})',
      if (definition.required) '*',
    ].join(' ');
    String? validate(String? value) {
      try {
        definition.parse(value);
        return null;
      } on FormatException catch (error) {
        return error.message;
      }
    }

    final choices =
        definition.type == 'BOOLEAN' ? const ['Yes', 'No'] : definition.choices;
    final fieldKey = ValueKey('spec-$categoryId-${definition.key}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: definition.type == 'CHOICE' || definition.type == 'BOOLEAN'
          ? DropdownButtonFormField<String>(
              key: fieldKey,
              initialValue: specificationValues[definition.key],
              decoration: InputDecoration(labelText: title),
              isExpanded: true,
              items: [
                for (final choice in choices)
                  DropdownMenuItem(value: choice, child: Text(choice)),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      specificationValues[definition.key] = value ?? '';
                    },
              validator: validate,
            )
          : TextFormField(
              key: fieldKey,
              initialValue: specificationValues[definition.key],
              decoration: InputDecoration(labelText: title),
              enabled: !busy,
              keyboardType: definition.type == 'TEXT'
                  ? TextInputType.text
                  : TextInputType.numberWithOptions(
                      signed: true, decimal: definition.type == 'DECIMAL'),
              onChanged: (value) {
                specificationValues[definition.key] = value;
              },
              validator: validate,
            ),
    );
  }

  Widget _selection({
    required String label,
    required String placeholder,
    required String? value,
    required VoidCallback onTap,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 7),
            OutlinedButton(
              onPressed: busy ? null : onTap,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                alignment: Alignment.centerLeft,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value ?? placeholder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: value == null
                            ? Theme.of(context).hintColor
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.keyboard_arrow_down_rounded),
                ],
              ),
            ),
          ],
        ),
      );

  static const _photoTooBig = 'Choose a photo of 8 MB or smaller.';
  static const _photoTypeHint =
      'Use a JPEG, PNG, WebP, GIF, BMP, HEIC, or AVIF photo.';

  String? _photoType(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'image/gif';
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4d) {
      return 'image/bmp';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') {
      final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
      if (brand == 'avif' || brand == 'avis') return 'image/avif';
      if (const {
        'heic',
        'heix',
        'hevc',
        'hevx',
        'heim',
        'heis',
      }.contains(brand)) {
        return 'image/heic';
      }
      if (const {'heif', 'mif1', 'msf1'}.contains(brand)) return 'image/heif';
    }
    return null;
  }

  Future<void> pickPhoto() async {
    SupplierPhotoPickerActivity.begin();
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
      );
      if (image == null || !mounted) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 8 * 1024 * 1024) {
        setState(() => error = _photoTooBig);
        return;
      }
      if (_photoType(bytes) == null) {
        setState(() => error = _photoTypeHint);
        return;
      }
      setState(() {
        photoBytes = bytes;
        uploadedImageUrl = null;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Unable to open this photo. Try again.');
      }
    } finally {
      SupplierPhotoPickerActivity.end();
    }
  }

  CatalogListingInput _input() => CatalogListingInput(
        productId: widget.original?.productId ?? selectedProduct?.id ?? '',
        sku: sku.text.trim(),
        productName: widget.original == null && selectedProduct == null
            ? productName.text
            : null,
        categoryId: categoryId,
        description: newProductDetails && description.text.trim().isNotEmpty
            ? description.text.trim()
            : null,
        specification: newProductDetails ? proposalSpecifications() : null,
        imageUrl: uploadedImageUrl,
        unitCode: unit ?? '',
        packSize: pack.text.trim(),
        minOrderQty: minimum.text.trim(),
        stepQty: step.text.trim(),
        maxOrderQty: maximum.text.trim().isEmpty ? null : maximum.text.trim(),
        unitPrice: price.text.trim(),
        mrpPaise:
            mrp.text.trim().isEmpty ? null : catalogPaiseFromRupees(mrp.text),
        taxRateBps: catalogTaxBasisPoints(taxBps.text.trim()),
        taxInclusive: inclusive,
      );

  Future<void> save() async {
    if (busy || uncertain) return;
    FocusScope.of(context).unfocus();
    if (photoBytes != null && remainingSlots == 0) {
      setState(() => error =
          'The gallery is full. Remove the selected photo or refresh the gallery capacity.');
      return;
    }
    if (form.currentState?.validate() != true) {
      setState(() => error =
          'Check the highlighted fields, including product details and price.');
      return;
    }
    if (widget.original == null &&
        selectedProduct == null &&
        productName.text.trim().isEmpty) {
      setState(() => error = 'Enter the product you have in your warehouse.');
      return;
    }
    if (widget.original == null &&
        widget.masters.categories.isNotEmpty &&
        categoryId == null) {
      setState(() => error = 'Choose a category, such as cement or steel.');
      return;
    }
    CatalogListingInput input;
    try {
      // Validate every field before uploading any photo.
      _input().validate();
      if (photoBytes != null && uploadedImageUrl == null) {
        final contentType = _photoType(photoBytes!);
        if (contentType == null) {
          setState(() => error = _photoTypeHint);
          return;
        }
        setState(() => busy = true);
        final savedImage = await widget.repository.uploadProductPhoto(
          supplierId: widget.supplierId,
          bytes: photoBytes!,
          contentType: contentType,
        );
        if (!mounted) return;
        uploadedImageUrl = savedImage;
      }
      input = _input();
      input.validate();
    } on SupplierV21Exception catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e.problem == SupplierV21Problem.authentication
            ? 'Your session needs verification. Check your account and try again.'
            : e.problem == SupplierV21Problem.forbidden
                ? 'You do not currently have permission to upload product photos.'
                : e.code == 'PAYLOAD_TOO_LARGE'
                    ? _photoTooBig
                    : e.code == 'UNSUPPORTED_IMAGE'
                        ? _photoTypeHint
                        : e.problem == SupplierV21Problem.network
                            ? 'Could not reach the server to upload your photo. Check your connection.'
                            : 'The photo could not be saved. Try another photo.';
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = 'Check the price, GST, and order quantities.';
      });
      return;
    }
    confirmedInput = input;
    // A successful photo upload was the first stage of this same save.
    // Release its busy flag synchronously before starting the listing write.
    busy = false;
    await _sendConfirmed();
  }

  Future<void> _sendConfirmed() async {
    final input = confirmedInput;
    if (input == null || busy || (uncertain && !canRetry)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final listing = widget.original == null
          ? await widget.repository.create(
              supplierId: widget.supplierId,
              input: input,
              idempotencyKey: intent,
            )
          : await widget.repository.update(
              supplierId: widget.supplierId,
              original: widget.original!,
              input: input,
            );
      if (!mounted) return;
      Navigator.pop(context, listing);
    } on SupplierV21Exception catch (e) {
      if (!mounted) return;
      setState(() {
        final wasUncertain = uncertain;
        retryAllowed = const {
          SupplierV21Problem.network,
          SupplierV21Problem.server,
          SupplierV21Problem.invalidResponse,
          SupplierV21Problem.rateLimited,
        }.contains(e.problem);
        uncertain = wasUncertain ||
            const {
              SupplierV21Problem.network,
              SupplierV21Problem.server,
              SupplierV21Problem.invalidResponse,
              SupplierV21Problem.rateLimited,
              SupplierV21Problem.conflict,
              SupplierV21Problem.forbidden,
              SupplierV21Problem.notFound,
              SupplierV21Problem.authentication,
              SupplierV21Problem.precondition,
            }.contains(e.problem);
        if (!uncertain) {
          confirmedInput = null;
          intent = _uuidIntent();
        }
        error = switch (e.problem) {
          SupplierV21Problem.conflict =>
            'The listing changed. Close and refresh before editing again.',
          SupplierV21Problem.forbidden ||
          SupplierV21Problem.notFound =>
            'Your supplier access changed. Recheck permission before editing.',
          SupplierV21Problem.network ||
          SupplierV21Problem.server ||
          SupplierV21Problem.invalidResponse ||
          SupplierV21Problem.rateLimited =>
            widget.original == null
                ? 'We could not confirm the save. Retry the same product or close and check your products.'
                : 'We could not confirm the save. Close and check your product before editing again.',
          _ => e.code == 'PAYLOAD_TOO_LARGE'
              ? _photoTooBig
              : e.code == 'UNSUPPORTED_IMAGE'
                  ? _photoTypeHint
                  : 'Could not save. Check all values and retry after review.',
        };
      });
    } catch (_) {
      if (mounted) {
        setState(
          () {
            uncertain = true;
            retryAllowed = false;
            error =
                'We could not confirm the save. Check your products before making another change.';
          },
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool get canRetry =>
      uncertain &&
      retryAllowed &&
      widget.original == null &&
      confirmedInput != null;

  Future<void> _close() async {
    if (busy || closing) return;
    closing = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title:
            Text(uncertain ? 'Close and check products?' : 'Discard changes?'),
        content: Text(uncertain
            ? 'The last save may have succeeded. Check your products before adding or editing it again.'
            : 'Any unsaved product details and selected photo will be lost.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(uncertain ? 'Stay here' : 'Keep editing')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(uncertain ? 'Close' : 'Discard')),
        ],
      ),
    );
    closing = false;
    if (mounted && confirmed == true) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope<CatalogListing>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_close());
        },
        child: SafeArea(
          child: BuildToPageWidth(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: context.splyzo.close,
                        onPressed: busy ? null : () => unawaited(_close()),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: Text(
                          widget.original == null
                              ? 'Add a product'
                              : 'Edit product',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ExcludeFocus(
                    excluding: busy || uncertain,
                    child: AbsorbPointer(
                      absorbing: busy || uncertain,
                      child: Form(
                        key: form,
                        child: SingleChildScrollView(
                          controller: scroll,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                  'Add a clear photo, product details and your price.'),
                              const SizedBox(height: 12),
                              Text(
                                '1. Product photo',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              const SizedBox(height: 8),
                              if (photoBytes != null)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: Image.memory(
                                    photoBytes!,
                                    height: 144,
                                    width: double.infinity,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Text(
                                        'This photo cannot be displayed.'),
                                  ),
                                )
                              else if (widget.original?.imageUrl != null)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: Image.network(
                                    widget.repository.client.origin
                                        .resolve(widget.original!.imageUrl!)
                                        .toString(),
                                    height: 144,
                                    width: double.infinity,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox(
                                      height: 48,
                                      child: Center(
                                          child: Icon(Icons.image_outlined)),
                                    ),
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: busy ||
                                        capacityLoading ||
                                        remainingSlots == 0
                                    ? null
                                    : () => unawaited(pickPhoto()),
                                icon: const Icon(
                                    Icons.add_photo_alternate_outlined),
                                label: Text(
                                  photoBytes == null &&
                                          widget.original?.imageUrl == null
                                      ? 'Add product photo (optional)'
                                      : 'Change product photo',
                                ),
                              ),
                              if (targetProductId != null)
                                Text(capacityLoading
                                    ? 'Checking photo space…'
                                    : remainingSlots == null
                                        ? 'Photo space will be checked when saving.'
                                        : '$remainingSlots of 12 photo spaces available, including photos in review.'),
                              if (targetProductId != null)
                                TextButton(
                                  onPressed: busy || capacityLoading
                                      ? null
                                      : () => unawaited(refreshCapacity()),
                                  child: const Text('Check photo space'),
                                ),
                              if (photoBytes != null)
                                TextButton(
                                  onPressed: busy || uncertain
                                      ? null
                                      : () => setState(() {
                                            photoBytes = null;
                                            uploadedImageUrl = null;
                                          }),
                                  child: const Text('Remove selected photo'),
                                ),
                              const SizedBox(height: 4),
                              Text(
                                'JPEG, PNG, WebP and other supported images, up to 8 MB.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 20),
                              if (widget.original == null) ...[
                                const BuildToSectionHeading(
                                    title: '2. Product details'),
                                const SizedBox(height: 12),
                                if (selectedProduct == null)
                                  _field(
                                    'Product name',
                                    productName,
                                    type: TextInputType.text,
                                    validator: (value) {
                                      final text = (value ?? '').trim();
                                      if (text.isEmpty &&
                                          selectedProduct == null) {
                                        return 'Enter the product name.';
                                      }
                                      if (text.length > 240) {
                                        return 'Use a shorter name.';
                                      }
                                      return null;
                                    },
                                  ),
                                _selection(
                                  label: 'Category *',
                                  placeholder: 'Select category',
                                  value: selectedCategory == null
                                      ? null
                                      : catalogCategoryLabel(selectedCategory!,
                                          widget.masters.categories),
                                  onTap: () => unawaited(_chooseCategory()),
                                ),
                                if (categoryId != null) ...[
                                  _selection(
                                      label: 'Find an existing product',
                                      placeholder: 'Search approved products',
                                      value: selectedProduct?.exactLabel,
                                      onTap: () => unawaited(_chooseProduct())),
                                  if (newProductDetails) ...[
                                    const SizedBox(height: 8),
                                    Text('Product details',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium),
                                    _field(
                                      'Description',
                                      description,
                                      maxLines: 4,
                                      type: TextInputType.multiline,
                                      optional: true,
                                      validator: (value) =>
                                          (value ?? '').trim().length > 3000
                                              ? 'Use up to 3000 characters.'
                                              : null,
                                    ),
                                    for (final definition in definitions!)
                                      _specificationField(definition),
                                    const Text(
                                      'These details will be reviewed by the catalog team.',
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  if (selectedProduct == null &&
                                      definitions == null)
                                    const Text(
                                      'Descriptions and specifications are not available on this server yet.',
                                    ),
                                  if (selectedProduct != null) ...[
                                    if (selectedProduct!.description != null)
                                      Text(selectedProduct!.description!),
                                    for (final entry in selectedProduct!
                                        .specification.entries)
                                      Text('${entry.key}: ${entry.value}'),
                                    _field('Your product code', sku,
                                        type: TextInputType.text,
                                        validator: (value) {
                                      try {
                                        catalogSku(value ?? '');
                                        return null;
                                      } on FormatException {
                                        return 'Use letters, numbers, dots, dashes or underscores.';
                                      }
                                    }),
                                    TextButton(
                                        onPressed: busy
                                            ? null
                                            : () {
                                                setState(() =>
                                                    selectedProduct = null);
                                                unawaited(refreshCapacity());
                                              },
                                        child: const Text(
                                            'Propose a new product instead')),
                                  ],
                                ],
                                FormField<String>(
                                  key: const Key('catalog-unit'),
                                  validator: (_) => unit == null
                                      ? 'Choose how you sell this material.'
                                      : null,
                                  builder: (state) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _selection(
                                        label: 'How do you sell it? *',
                                        placeholder:
                                            'Select unit (bag, kg, tonne, piece...)',
                                        value: sellingUnits
                                            .where((item) => item.code == unit)
                                            .map((item) => item.name)
                                            .firstOrNull,
                                        onTap: () {
                                          state.didChange(unit);
                                          unawaited(
                                            _chooseUnit().then(
                                                (_) => state.didChange(unit)),
                                          );
                                        },
                                      ),
                                      if (state.hasError)
                                        Text(
                                          state.errorText!,
                                          style: const TextStyle(
                                              color: BuildToPalette.danger),
                                        ),
                                    ],
                                  ),
                                ),
                              ] else
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    'Sold as ${widget.original!.unitCode}. '
                                    'To use another unit, add it as a new product.',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ),
                              const SizedBox(height: 12),
                              const BuildToSectionHeading(
                                title: '3. Price and selling details',
                                subtitle:
                                    'Set your selling price, tax and pack quantity.',
                              ),
                              const SizedBox(height: 12),
                              _field(
                                'Your price (₹)',
                                price,
                                validator: _price,
                                style:
                                    Theme.of(context).textTheme.headlineSmall,
                              ),
                              Text('GST rate *',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final rate in const [
                                    '0',
                                    '5',
                                    '12',
                                    '18',
                                    '28'
                                  ])
                                    ChoiceChip(
                                      label: Text('$rate%'),
                                      selected: taxBps.text.trim() == rate,
                                      onSelected: busy
                                          ? null
                                          : (selected) {
                                              if (!selected) return;
                                              setState(
                                                  () => taxBps.text = rate);
                                            },
                                    ),
                                ],
                              ),
                              if (!const [
                                '0',
                                '5',
                                '12',
                                '18',
                                '28',
                              ].contains(taxBps.text.trim()))
                                _field(
                                  'GST %',
                                  taxBps,
                                  validator: (value) {
                                    try {
                                      catalogTaxBasisPoints(
                                          (value ?? '').trim());
                                      return null;
                                    } on FormatException {
                                      return 'Enter a GST rate from 0 to 100.';
                                    }
                                  },
                                ),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                    'This price already includes GST'),
                                value: inclusive,
                                onChanged: busy
                                    ? null
                                    : (value) =>
                                        setState(() => inclusive = value),
                              ),
                              ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                maintainState: true,
                                title: const Text(
                                    'Order limits and printed price'),
                                subtitle: const Text(
                                  'Pack size and order limits. Leave these as 1 for most products.',
                                ),
                                children: [
                                  _field('Units per pack', pack,
                                      validator: _quantity),
                                  _field('Minimum order quantity', minimum,
                                      validator: _quantity),
                                  _field('Order quantity step', step,
                                      validator: _quantity),
                                  _field(
                                    'Maximum order quantity',
                                    maximum,
                                    optional: true,
                                    validator: (value) =>
                                        (value ?? '').trim().isEmpty
                                            ? null
                                            : _quantity(value),
                                  ),
                                  _field(
                                    'Printed price / MRP (₹)',
                                    mrp,
                                    optional: true,
                                    validator: (value) {
                                      if ((value ?? '').trim().isEmpty) {
                                        return null;
                                      }
                                      try {
                                        catalogPaiseFromRupees(value!.trim());
                                        return null;
                                      } on FormatException {
                                        return 'Enter rupees, such as 399 or 399.50.';
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Material(
                  color: BuildToPalette.white,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (error != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 88),
                            child: SingleChildScrollView(
                              child: Text(error!,
                                  key: const Key('catalog-editor-error'),
                                  style: const TextStyle(
                                      color: BuildToPalette.danger)),
                            ),
                          ),
                        BuildToPrimaryButton(
                          key: const Key('catalog-save-product'),
                          label: uncertain
                              ? (canRetry
                                  ? 'Retry same product'
                                  : 'Close and check')
                              : widget.original == null
                                  ? 'Submit for approval'
                                  : 'Save changes',
                          icon: Icons.check_rounded,
                          busy: busy,
                          onPressed: busy
                              ? null
                              : () => unawaited(
                                    uncertain
                                        ? (canRetry
                                            ? _sendConfirmed()
                                            : _close())
                                        : save(),
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
