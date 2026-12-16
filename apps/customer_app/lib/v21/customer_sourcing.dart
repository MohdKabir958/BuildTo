import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';

String suggestionStatus(Object? status) => switch (status) {
      'NEW' => 'Received',
      'UNDER_REVIEW' => 'Under review',
      'SOURCED' => 'Product found',
      'DECLINED' => 'Unable to source',
      'DUPLICATE' => 'Already reviewed',
      _ => 'Status unavailable',
    };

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
      appBar: AppBar(title: const Text('Suggest a product')),
      body: SignedIn(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('Cannot find the material you need? Tell our team.'),
              const SizedBox(height: 16),
              TextFormField(
                controller: material,
                enabled: submitted == null,
                decoration: const InputDecoration(labelText: 'Material name *'),
                maxLength: 240,
                validator: (value) => (value ?? '').trim().length < 2
                    ? 'Enter a material name.'
                    : null,
              ),
              for (final entry in [
                ('Brand (optional)', brand, 160),
                ('Size or specification (optional)', size, 160),
                ('Quantity needed (optional)', quantity, 100),
                ('Additional notes (optional)', notes, 2000),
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
              const Text(
                  'Do not include phone numbers, addresses or private contact details.'),
              const SizedBox(height: 16),
              ActionButton(
                  submitted == null
                      ? 'Send suggestion'
                      : 'Retry same suggestion', () async {
                if (submitEpoch != null && submitEpoch != session.epoch) {
                  throw const CustomerProblem(
                      'Your account changed. Open a new suggestion.');
                }
                if (submitted == null) {
                  if (!form.currentState!.validate()) return;
                  final epoch = session.epoch;
                  if (!await session.api.supports('sourcing.requests')) {
                    throw const CustomerProblem(
                        'Product suggestions are not available on this server yet.');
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
                  result = object(await session.api.call(
                    '/api/v2/me/product-suggestions',
                    method: 'POST',
                    body: submitted!,
                    key: key,
                  ));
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
                final id = field(result, 'id');
                if (id.isEmpty) {
                  throw const CustomerProblem(
                      'Could not verify suggestion. Retry the same request.');
                }
                Navigator.of(context).pushReplacement(MaterialPageRoute(
                  builder: (_) => SuggestionDetailPage(id),
                ));
              }),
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
  @override
  Widget build(BuildContext context) {
    final s = CustomerScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('My product suggestions')),
      body: SignedIn(
        child: RemotePage<Data>(
          key: ValueKey('${s.epoch}|$cursor'),
          retainDuringRefresh: true,
          load: () async {
            final page = object(await s.api.call(
              '/api/v2/me/product-suggestions',
              query: {if (cursor != null) 'cursor': cursor!},
            ));
            if (page['items'] is! List) {
              throw const CustomerProblem(
                  'Could not read your product suggestions. Please retry.');
            }
            return page;
          },
          builder: (data, reload) => ListView(
            padding: const EdgeInsets.all(20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              ActionButton('Suggest a product', () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const SuggestProductPage(),
                ));
                if (mounted) {
                  if (cursor != null) {
                    setState(() => cursor = null);
                  } else {
                    await reload();
                  }
                }
              }),
              const SizedBox(height: 16),
              if (rows(data).isEmpty)
                const EmptyState('No suggestions yet',
                    'Can’t find a material in the catalog? Send us a request using Suggest a product above.')
              else
                const Section('Your requests'),
              for (final item in rows(data))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Panel(
                      padding: 8,
                      child: ListTile(
                        leading: const Icon(Icons.inventory_2_outlined,
                            color: accent),
                        title: Text(field(item, 'materialName')),
                        subtitle: Text(suggestionStatus(item['status'])),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                SuggestionDetailPage(field(item, 'id')),
                          ));
                          if (mounted) await reload();
                        },
                      )),
                ),
              if (data['nextCursor'] != null)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => cursor = field(data, 'nextCursor')),
                  child: const Text('Earlier suggestions'),
                ),
              if (cursor != null)
                OutlinedButton(
                  onPressed: () => setState(() => cursor = null),
                  child: const Text('Latest suggestions'),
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
      appBar: AppBar(title: const Text('Product suggestion')),
      body: SignedIn(
        child: RemotePage<Data>(
          key: ValueKey('${s.epoch}|$id'),
          load: () async =>
              object(await s.api.call('/api/v2/me/product-suggestions/$id')),
          builder: (data, reload) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(field(data, 'materialName'),
                  style: Theme.of(context).textTheme.headlineSmall),
              Text(suggestionStatus(data['status'])),
              const SizedBox(height: 12),
              for (final entry in [
                ('Reference', 'publicNumber'),
                ('Brand', 'brandText'),
                ('Size', 'sizeText'),
                ('Quantity', 'quantityText'),
                ('Notes', 'notes'),
              ])
                if (field(data, entry.$2).isNotEmpty)
                  ListTile(
                      title: Text(entry.$1),
                      subtitle: Text(field(data, entry.$2))),
              if (data['sourcedProductId'] != null)
                ActionButton('View material', () async {
                  final product = await s.api
                      .productDetail(field(data, 'sourcedProductId'));
                  if (context.mounted) push(context, ProductPage(product));
                }),
              const Section('Updates'),
              for (final event in rows(data['history']))
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(suggestionStatus(event['status'])),
                  subtitle: Text(field(event, 'createdAt').split('T').first),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
