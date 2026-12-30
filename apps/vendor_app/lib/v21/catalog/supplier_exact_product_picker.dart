import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'supplier_catalog_models.dart';
import 'supplier_catalog_repository.dart';
import '../design/buildto_components.dart';

class SupplierExactProductPicker extends StatefulWidget {
  const SupplierExactProductPicker(
      {super.key, required this.repository, required this.categoryId});
  final SupplierCatalogRepository repository;
  final String categoryId;
  @override
  State<SupplierExactProductPicker> createState() =>
      _SupplierExactProductPickerState();
}

class _SupplierExactProductPickerState
    extends State<SupplierExactProductPicker> {
  final search = TextEditingController();
  Timer? debounce;
  int generation = 0;
  List<CatalogProduct> rows = [];
  String? cursor, error;
  bool loading = true;
  bool truncated = false;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void dispose() {
    generation++;
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (more && (loading || cursor == null)) return;
    final ticket = ++generation;
    final prior = more ? cursor : null;
    setState(() {
      loading = true;
      error = null;
      if (!more) {
        rows = [];
        cursor = null;
        truncated = false;
      }
    });
    try {
      final result = await widget.repository.products(
          search: search.text, categoryId: widget.categoryId, cursor: prior);
      if (!mounted || ticket != generation) return;
      if (prior != null && result.nextCursor == prior) {
        throw const FormatException('Repeated cursor');
      }
      setState(() {
        rows = [
          ...rows,
          ...result.items.where((x) => !rows.any((r) => r.id == x.id))
        ];
        cursor = result.nextCursor;
        truncated = result.truncated;
      });
    } catch (_) {
      if (mounted && ticket == generation) {
        setState(
            () => error = context.splyzo.couldNotLoadApprovedProductsRetry);
      }
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text('Select exact material option',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
                controller: search,
                maxLength: 80,
                decoration: const InputDecoration(
                    labelText: 'Search approved products',
                    prefixIcon: Icon(Icons.search)),
                onChanged: (_) {
                  debounce?.cancel();
                  generation++;
                  setState(() {
                    rows = [];
                    cursor = null;
                    truncated = false;
                    loading = true;
                    error = null;
                  });
                  debounce = Timer(const Duration(milliseconds: 300),
                      () => unawaited(load()));
                }),
            if (loading) const BuildToLoadingBar(),
            if (error != null)
              TextButton(
                  onPressed: () => unawaited(load()), child: Text(error!)),
            Expanded(
                child: !loading && rows.isEmpty && error == null
                    ? const Center(
                        child: Text('No matching approved products.'))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final product = rows[i];
                          return ListTile(
                              title: Text(product.exactLabel),
                              subtitle: Text(product.categoryName),
                              onTap: loading
                                  ? null
                                  : () => Navigator.pop(context, product));
                        })),
            if (cursor != null)
              OutlinedButton(
                  onPressed: loading ? null : () => unawaited(load(more: true)),
                  child: const Text('Load more products'))
            else if (truncated)
              Text(context.splyzo.moreListItemsExist),
          ])));
}
