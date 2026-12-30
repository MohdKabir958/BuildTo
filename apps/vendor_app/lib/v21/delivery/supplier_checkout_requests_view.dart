import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../catalog/supplier_catalog_models.dart';
import 'supplier_delivery_repository.dart';
import '../design/buildto_components.dart';

class SupplierCheckoutRequestsView extends StatefulWidget {
  const SupplierCheckoutRequestsView(
      {super.key, required this.repository, required this.supplierId});
  final SupplierDeliveryRepository repository;
  final String supplierId;

  @override
  State<SupplierCheckoutRequestsView> createState() =>
      _SupplierCheckoutRequestsViewState();
}

class _SupplierCheckoutRequestsViewState
    extends State<SupplierCheckoutRequestsView> {
  late Future<Map<String, dynamic>> request;
  String? cursor;
  bool busy = false;
  final previous = <String?>[];

  @override
  void initState() {
    super.initState();
    request = widget.repository.checkoutRequests(widget.supplierId);
  }

  Future<void> reload({bool reset = false}) async {
    if (!mounted) return;
    setState(() {
      if (reset) {
        cursor = null;
        previous.clear();
      }
      request =
          widget.repository.checkoutRequests(widget.supplierId, cursor: cursor);
    });
    try {
      await request;
    } catch (_) {
      // FutureBuilder displays the failure.
    }
  }

  String dateLabel(DateTime value) {
    final ist = value.toUtc().add(const Duration(hours: 5, minutes: 30));
    final labels = MaterialLocalizations.of(context);
    return '${labels.formatMediumDate(ist)}, ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(ist))} IST';
  }

  Future<DateTime?> pick(DateTime? start) async {
    final today =
        DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final initial =
        start?.toUtc().add(const Duration(hours: 5, minutes: 30)) ?? today;
    final day = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: today,
        lastDate: today.add(const Duration(days: 365)));
    if (!mounted || day == null) return null;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (!mounted || time == null) return null;
    return DateTime.utc(day.year, day.month, day.day, time.hour, time.minute)
        .subtract(const Duration(hours: 5, minutes: 30));
  }

  Future<void> act(String id, {bool revoke = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (revoke) {
        final yes = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
                    title: const Text('Withdraw delivery confirmation?'),
                    content: const Text(
                        'The customer must request a new price quote and confirm delivery again.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Withdraw'))
                    ]));
        if (!mounted || yes != true) return;
        await widget.repository.revokeCheckout(widget.supplierId, id);
      } else {
        final from = await pick(null);
        if (!mounted || from == null) return;
        final until = await pick(from);
        if (!mounted || until == null) return;
        if (!from.isAfter(DateTime.now()) || !until.isAfter(from)) {
          throw const FormatException('Choose a future delivery window.');
        }
        final yes = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
                    title: const Text('Confirm delivery window?'),
                    content: Text(
                        '${dateLabel(from)} to ${dateLabel(until)}. Confirm only if you can deliver the listed quantities.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Confirm delivery'))
                    ]));
        if (!mounted || yes != true) return;
        await widget.repository
            .confirmCheckout(widget.supplierId, id, from, until);
      }
      if (mounted) await reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Delivery update was not confirmed. Check the latest request before trying again.')));
        await reload();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Customer delivery requests'), actions: [
        IconButton(
            tooltip: context.splyzo.refresh,
            onPressed: busy ? null : () => reload(reset: true),
            icon: const Icon(Icons.refresh))
      ]),
      body: SafeArea(
          child: FutureBuilder<Map<String, dynamic>>(
              future: request,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: BuildToLoadingIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                      child: TextButton(
                          onPressed: busy ? null : () => reload(reset: true),
                          child: const Text(
                              'Could not load requests. Try again.')));
                }
                final page = snapshot.data!;
                final rawItems = page['items'];
                if (rawItems is! List ||
                    rawItems.any((row) => row is! Map<String, dynamic>)) {
                  return Center(
                      child: TextButton(
                          onPressed: busy ? null : () => reload(reset: true),
                          child: const Text(
                              'Could not load requests. Try again.')));
                }
                final items = rawItems.cast<Map<String, dynamic>>();
                final rawCursor = page['nextCursor'];
                final nextCursor = rawCursor is String && rawCursor.isNotEmpty
                    ? rawCursor
                    : null;
                return ListView(padding: const EdgeInsets.all(16), children: [
                  const Text(
                      'Confirm a delivery window so the customer can place the order. Times are in IST.'),
                  if (items.isEmpty) const Text('No open delivery requests.'),
                  for (final row in items) _requestCard(row),
                  if (previous.isNotEmpty)
                    OutlinedButton(
                        onPressed: busy
                            ? null
                            : () {
                                cursor = previous.removeLast();
                                reload();
                              },
                        child: const Text('Previous page')),
                  if (nextCursor != null)
                    OutlinedButton(
                        onPressed: busy
                            ? null
                            : () {
                                previous.add(cursor);
                                cursor = nextCursor;
                                reload();
                              },
                        child: const Text('More requests'))
                ]);
              })));

  Widget _requestCard(Map<String, dynamic> row) {
    final id = catalogId(row['quoteId']);
    final location = catalogObject(row['location']);
    final expires = DateTime.tryParse('${row['expiresAt']}');
    final confirmation =
        row['confirmation'] == null ? null : catalogObject(row['confirmation']);
    final revoked = confirmation?['revokedAt'] != null;
    final active = expires != null && expires.isAfter(DateTime.now());
    final from = DateTime.tryParse('${confirmation?['deliveryFrom']}');
    final until = DateTime.tryParse('${confirmation?['deliveryUntil']}');
    final rawLines = row['items'];
    final lines = rawLines is List ? rawLines : const <dynamic>[];
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  [
                    location['locality'],
                    location['city'],
                    location['postalCode']
                  ].whereType<String>().join(', '),
                  style: Theme.of(context).textTheme.titleMedium),
              if (expires != null) ...[
                Text('Quote expires: ${dateLabel(expires)}'),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SplyzoCountdown(
                      deadline: expires, label: context.splyzo.quoteTimeLeft),
                ),
                const SizedBox(height: 6),
              ],
              for (final raw in lines)
                if (raw is Map<String, dynamic>)
                  Text(
                      '${raw['name']} — ${raw['quantity']} ${raw['unitCode']}'),
              if (revoked)
                const Text('Withdrawn. Customer needs a new quote.')
              else if (confirmation != null && from != null && until != null)
                Text(
                    '${context.splyzo.deliveryTime}: ${splyzoHumanDeliveryWindow(from, until, context.splyzo) ?? '${dateLabel(from)} – ${dateLabel(until)}'}'),
              if (confirmation == null)
                FilledButton(
                    onPressed: busy || !active ? null : () => act(id),
                    child: const Text('Choose delivery window'))
              else if (!revoked)
                OutlinedButton(
                    onPressed:
                        busy || !active ? null : () => act(id, revoke: true),
                    child: const Text('Withdraw confirmation'))
            ])));
  }
}
