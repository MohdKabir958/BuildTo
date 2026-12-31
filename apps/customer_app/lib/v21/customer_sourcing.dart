import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';

/// Exact backend DTO validation for a customer suggestion (customerDTO
/// in backend sourcing-service): origin is CUSTOMER, or UNKNOWN for a
/// legacy row predating origin tracking (never SUPPLIER in the customer
/// list), no supplier origin, status is known, and history truncation
/// is a boolean when present. The DTO carries no customerId. Anything
/// else is a contract break, never rendered as the customer's request.
Data validateCustomerSuggestion(Data data) {
  bool text(Object? v) => v is String && v.isNotEmpty;
  bool nullableText(Object? v) => v == null || text(v);
  if (!text(data['id']) ||
      !text(data['publicNumber']) ||
      !text(data['materialName']) ||
      !const {'CUSTOMER', 'UNKNOWN'}.contains(data['originType']) ||
      !nullableText(data['customerName']) ||
      data['originSupplierId'] != null ||
      !const {'NEW', 'UNDER_REVIEW', 'SOURCED', 'DECLINED', 'DUPLICATE'}
          .contains(data['status']) ||
      (data.containsKey('history') && data['history'] is! List) ||
      (data.containsKey('historyTruncated') &&
          data['historyTruncated'] is! bool)) {
    throw const CustomerProblem.of(
      CustomerProblemKind.unexpectedServiceResponsePleaseRetry,
    );
  }
  return data;
}

class SuggestProductPage extends StatefulWidget {
  const SuggestProductPage({super.key, this.search = '', this.categoryId});
  final String search;
  final String? categoryId;
  @override
  State<SuggestProductPage> createState() => _SuggestProductPageState();
}

class _SuggestProductPageState extends State<SuggestProductPage> {
  final form = GlobalKey<FormState>();
  late final material = TextEditingController(text: widget.search);
  final brand = TextEditingController(),
      size = TextEditingController(),
      quantity = TextEditingController(),
      notes = TextEditingController();
  String key = requestKey();
  Data? submitted;
  int? submitEpoch;

  @override
  void dispose() {
    for (final controller in [material, brand, size, quantity, notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = CustomerScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).suggestProduct),
      ),
      body: SignedIn(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                SplyzoLanguageScope.of(context).cannotFindMaterialNeedTellTeam,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: material,
                enabled: submitted == null,
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).materialName,
                ),
                maxLength: 240,
                validator: (value) => (value ?? '').trim().length < 2
                    ? SplyzoLanguageScope.of(context).enterMaterialName
                    : null,
              ),
              for (final entry in [
                (SplyzoLanguageScope.of(context).brandOptional, brand, 160),
                (
                  SplyzoLanguageScope.of(context).sizeSpecificationOptional,
                  size,
                  160
                ),
                (
                  SplyzoLanguageScope.of(context).quantityNeededOptional,
                  quantity,
                  100
                ),
                (
                  SplyzoLanguageScope.of(context).additionalNotesOptional,
                  notes,
                  2000
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: entry.$2,
                    enabled: submitted == null,
                    maxLength: entry.$3,
                    decoration: InputDecoration(labelText: entry.$1),
                  ),
                ),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).includePhoneNumbersAddressesPrivateContact,
              ),
              const SizedBox(height: 16),
              ActionButton(
                submitted == null
                    ? SplyzoLanguageScope.of(context).sendSuggestion
                    : SplyzoLanguageScope.of(context).retrySameSuggestion,
                () async {
                  if (submitEpoch != null && submitEpoch != session.epoch) {
                    throw const CustomerProblem.of(
                      CustomerProblemKind.yourAccountChangedOpenNewSuggestion,
                    );
                  }
                  if (submitted == null) {
                    if (!form.currentState!.validate()) return;
                    final epoch = session.epoch;
                    if (!await session.api.supports('sourcing.requests')) {
                      throw const CustomerProblem.of(
                        CustomerProblemKind
                            .productSuggestionsAreNotAvailableOnThis,
                      );
                    }
                    if (!mounted || session.epoch != epoch) return;
                    submitEpoch = epoch;
                    setState(() {
                      submitted = {
                        if (widget.categoryId != null)
                          'categoryId': widget.categoryId,
                        if (widget.search.trim().isNotEmpty)
                          'searchContext': widget.search.trim(),
                        'materialName': material.text.trim(),
                        if (brand.text.trim().isNotEmpty)
                          'brandText': brand.text.trim(),
                        if (size.text.trim().isNotEmpty)
                          'sizeText': size.text.trim(),
                        if (quantity.text.trim().isNotEmpty)
                          'quantityText': quantity.text.trim(),
                        if (notes.text.trim().isNotEmpty)
                          'notes': notes.text.trim(),
                      };
                    });
                  }
                  final Data result;
                  try {
                    result = object(
                      await session.api.call(
                        '/api/v2/me/product-suggestions',
                        method: 'POST',
                        body: submitted!,
                        key: key,
                      ),
                    );
                  } on CustomerProblem catch (problem) {
                    // Only a definite validation rejection permits a new payload.
                    // Keep the same key and body for ambiguous network outcomes.
                    if (mounted &&
                        submitEpoch == session.epoch &&
                        [400, 422].contains(problem.status)) {
                      setState(() {
                        submitted = null;
                        submitEpoch = null;
                        key = requestKey();
                      });
                    }
                    rethrow;
                  }
                  if (!context.mounted || submitEpoch != session.epoch) return;
                  final String id;
                  try {
                    id = field(validateCustomerSuggestion(result), 'id');
                  } on CustomerProblem {
                    throw const CustomerProblem.of(
                      CustomerProblemKind
                          .couldNotVerifySuggestionRetrySameRequest,
                    );
                  }
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => SuggestionDetailPage(id)),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SuggestionsPage extends StatefulWidget {
  const SuggestionsPage({super.key});
  @override
  State<SuggestionsPage> createState() => _SuggestionsPageState();
}

class _SuggestionsPageState extends State<SuggestionsPage> {
  String? cursor;
  final _seenCursors = <String>{};
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).mySuggestions),
      ),
      body: SignedIn(
        child: RemotePage<CustomerPage>(
          key: ValueKey('${s.epoch}|$cursor'),
          retainDuringRefresh: true,
          load: () async {
            final requested = cursor;
            if (requested == null) {
              _seenCursors.clear();
            } else {
              _seenCursors.add(requested);
            }
            final result = page(
              await s.api.call(
                '/api/v2/me/product-suggestions',
                query: {if (requested != null) 'cursor': requested},
              ),
            );
            for (final item in result.items) {
              validateCustomerSuggestion(item);
            }
            return result;
          },
          builder: (data, reload) => ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              ActionButton(
                SplyzoLanguageScope.of(context).suggestProduct,
                () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SuggestProductPage(),
                    ),
                  );
                  if (mounted) {
                    if (cursor != null) {
                      setState(() => cursor = null);
                    } else {
                      await reload();
                    }
                  }
                },
              ),
              const SizedBox(height: 16),
              if (data.items.isEmpty && !data.capped)
                EmptyState(
                  SplyzoLanguageScope.of(context).suggestionsYet,
                  SplyzoLanguageScope.of(context).tFindMaterialCatalogSendUs,
                )
              else if (data.items.isNotEmpty)
                Section(SplyzoLanguageScope.of(context).requests),
              for (final item in data.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Panel(
                    padding: 8,
                    child: ListTile(
                      leading: const Icon(
                        Icons.inventory_2_outlined,
                        color: accent,
                      ),
                      title: Text(field(item, 'materialName')),
                      subtitle: Text(
                        '${SplyzoLanguageScope.of(context).suggestionStatusLabel('${item['status']}')} · '
                        '${SplyzoLanguageScope.of(context).suggestionOriginCustomer(item['customerName'] as String?)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                SuggestionDetailPage(field(item, 'id')),
                          ),
                        );
                        if (mounted) await reload();
                      },
                    ),
                  ),
                ),
              MoreItemsDisclosure(
                show: data.capped ||
                    (data.nextCursor != null &&
                        (data.nextCursor == cursor ||
                            _seenCursors.contains(data.nextCursor))),
              ),
              if (data.nextCursor != null &&
                  data.nextCursor != cursor &&
                  !_seenCursors.contains(data.nextCursor))
                OutlinedButton(
                  onPressed: () => setState(() => cursor = data.nextCursor),
                  child: Text(
                    SplyzoLanguageScope.of(context).earlierSuggestions,
                  ),
                ),
              if (cursor != null)
                OutlinedButton(
                  onPressed: () => setState(() {
                    cursor = null;
                    _seenCursors.clear();
                  }),
                  child: Text(
                    SplyzoLanguageScope.of(context).latestSuggestions,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SuggestionDetailPage extends StatelessWidget {
  const SuggestionDetailPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).productSuggestion),
      ),
      body: SignedIn(
        child: RemotePage<Data>(
          key: ValueKey('${s.epoch}|$id'),
          load: () async => validateCustomerSuggestion(
              object(await s.api.call('/api/v2/me/product-suggestions/$id'))),
          builder: (data, reload) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                field(data, 'materialName'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).suggestionStatusLabel('${data['status']}'),
              ),
              Text(
                SplyzoLanguageScope.of(context)
                    .suggestionOriginCustomer(data['customerName'] as String?),
              ),
              const SizedBox(height: 12),
              for (final entry in [
                (SplyzoLanguageScope.of(context).reference, 'publicNumber'),
                (SplyzoLanguageScope.of(context).brand, 'brandText'),
                (SplyzoLanguageScope.of(context).size, 'sizeText'),
                (SplyzoLanguageScope.of(context).quantity, 'quantityText'),
                (SplyzoLanguageScope.of(context).notes, 'notes'),
              ])
                if (field(data, entry.$2).isNotEmpty)
                  ListTile(
                    title: Text(entry.$1),
                    subtitle: Text(field(data, entry.$2)),
                  ),
              if (data['sourcedProductId'] != null)
                ActionButton(
                  SplyzoLanguageScope.of(context).viewMaterial,
                  () async {
                    final product = await s.api.productDetail(
                      field(data, 'sourcedProductId'),
                    );
                    if (context.mounted) push(context, ProductPage(product));
                  },
                ),
              Section(SplyzoLanguageScope.of(context).updates),
              if (data['historyTruncated'] == true)
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(
                    SplyzoLanguageScope.of(context).suggestionHistoryTruncated,
                  ),
                ),
              for (final event in rows(data['history']))
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).suggestionStatusLabel('${event['status']}'),
                  ),
                  subtitle: Text(field(event, 'createdAt').split('T').first),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
