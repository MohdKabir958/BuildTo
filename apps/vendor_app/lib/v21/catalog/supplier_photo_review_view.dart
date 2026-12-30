import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';
import 'supplier_photo_picker_activity.dart';
import 'supplier_photo_type.dart';
import '../design/buildto_components.dart';

class SupplierPhotoReviewView extends StatefulWidget {
  const SupplierPhotoReviewView(
      {super.key, required this.repository, required this.listing});
  final SupplierCatalogRepository repository;
  final CatalogListing listing;
  @override
  State<SupplierPhotoReviewView> createState() =>
      _SupplierPhotoReviewViewState();
}

class _SupplierPhotoReviewViewState extends State<SupplierPhotoReviewView> {
  List<SupplierPhotoSubmission> rows = [];
  bool busy = false, loading = true;
  String? error;
  Uint8List? preview;
  String? nextCursor;
  bool truncated = false;
  int? remainingSlots;
  String get supplier => widget.listing.supplierId;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load({bool more = false}) async {
    if (!mounted || (more && (loading || nextCursor == null))) return;
    final cursor = more ? nextCursor : null;
    setState(() {
      loading = true;
      error = null;
      if (!more) {
        rows = [];
        nextCursor = null;
        truncated = false;
        remainingSlots = null;
        preview = null;
      }
    });
    try {
      final page =
          await widget.repository.photoPage(widget.listing, cursor: cursor);
      if (mounted) {
        setState(() {
          rows = [
            ...rows,
            ...page.items.where((x) => !rows.any((r) => r.id == x.id))
          ];
          nextCursor = page.nextCursor;
          truncated = page.truncated;
          remainingSlots = page.remainingSlots;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
            () => error = context.splyzo.unableToVerifyYourPhotoSubmissions);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
      if (mounted) await load();
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() =>
            error = context.splyzo.actionNotConfirmedRefreshBeforeRetrying);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> upload() async {
    if (busy || remainingSlots == 0) return;
    await run(() async {
      SupplierPhotoPickerActivity.begin();
      try {
        final file = await ImagePicker().pickImage(
            source: ImageSource.gallery,
            maxWidth: 1600,
            maxHeight: 1600,
            imageQuality: 85,
            requestFullMetadata: false);
        if (file == null || !mounted) return;
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
          throw const FormatException('Invalid photo size');
        }
        // Bytes decide the type. Unknown bytes are rejected; a
        // picker-supplied mime type or a default never substitutes.
        final type = supplierDetectPhotoType(bytes);
        if (type == null) {
          throw const FormatException(supplierPhotoTypeHint);
        }
        final url = await widget.repository.uploadProductPhoto(
            supplierId: supplier, bytes: bytes, contentType: type);
        if (!mounted) return;
        await widget.repository
            .submitPhoto(widget.listing, catalogId(url.split('/').last));
      } finally {
        SupplierPhotoPickerActivity.end();
      }
    });
  }

  Future<void> showPreview(String id) async {
    if (busy) return;
    setState(() {
      busy = true;
      preview = null;
      error = null;
    });
    try {
      final bytes = await widget.repository.photoPreview(supplier, id);
      if (mounted) setState(() => preview = bytes);
    } catch (_) {
      if (mounted) {
        setState(() => error = context.splyzo.privatePreviewUnavailable);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Photo submissions',
            style: Theme.of(context).textTheme.titleLarge),
        const Text(
            'Only approved photos appear in the shared catalog. You cannot reorder or remove another supplier’s photos.'),
        const SizedBox(height: 12),
        Text(remainingSlots == null
            ? 'Photo capacity is checked when submitting.'
            : '$remainingSlots of 12 gallery slots available (including pending reviews).'),
        if (remainingSlots == 0)
          const Text(
              'Gallery full. Withdraw your pending photo or ask support to review the gallery.'),
        FilledButton.icon(
            onPressed: busy || loading || remainingSlots == 0
                ? null
                : () => unawaited(upload()),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Upload photo for review')),
        OutlinedButton(
            onPressed: busy || loading ? null : () => unawaited(load()),
            child: const Text('Refresh photo status')),
        if (loading || busy) const BuildToLoadingBar(),
        if (error != null)
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (preview != null)
          Image.memory(preview!,
              height: 200,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Text(
                  'This format cannot be displayed on this device.')),
        if (!loading && rows.isEmpty) const Text('No photo submissions yet.'),
        if (nextCursor != null)
          OutlinedButton(
              onPressed:
                  busy || loading ? null : () => unawaited(load(more: true)),
              child: const Text('Load more photo submissions'))
        else if (truncated)
          Text(context.splyzo.moreListItemsExist),
        for (final row in rows)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.status == 'DRAFT'
                            ? (row.productId == null
                                ? 'Uploaded, not submitted'
                                : 'Awaiting approval')
                            : row.status),
                        Text(row.id,
                            style: Theme.of(context).textTheme.bodySmall),
                        Wrap(spacing: 8, children: [
                          TextButton(
                              onPressed: busy
                                  ? null
                                  : () => unawaited(showPreview(row.id)),
                              child: const Text('Private preview')),
                          if (row.status == 'DRAFT' && row.productId == null)
                            TextButton(
                                onPressed: busy
                                    ? null
                                    : () => unawaited(run(() => widget
                                        .repository
                                        .submitPhoto(widget.listing, row.id))),
                                child: const Text('Submit for this product')),
                          if (row.status == 'DRAFT')
                            TextButton(
                                onPressed: busy
                                    ? null
                                    : () async {
                                        final yes = await showDialog<bool>(
                                            context: context,
                                            builder: (d) => AlertDialog(
                                                    title: Text(context
                                                        .splyzo.withdrawPhoto),
                                                    content: Text(context.splyzo
                                                        .thisSubmissionWillNoLongerBeReviewed),
                                                    actions: [
                                                      TextButton(
                                                          onPressed: () =>
                                                              Navigator.pop(
                                                                  d, false),
                                                          child: const Text(
                                                              'Cancel')),
                                                      TextButton(
                                                          onPressed: () =>
                                                              Navigator.pop(
                                                                  d, true),
                                                          child: Text(context
                                                              .splyzo.withdraw))
                                                    ]));
                                        if (mounted && yes == true) {
                                          await run(() => widget.repository
                                              .withdrawPhoto(supplier, row.id));
                                        }
                                      },
                                child: Text(context.splyzo.withdraw)),
                        ]),
                      ]))),
      ]));
}
