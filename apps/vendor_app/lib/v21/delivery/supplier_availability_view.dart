import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../catalog/catalog_search_sheet.dart';
import '../catalog/supplier_catalog_repository.dart';
import 'supplier_delivery_models.dart';
import 'supplier_delivery_repository.dart';
import '../design/buildto_components.dart';

List<List<int>> parseOpeningWindows(String input) {
  if (input.trim().isEmpty) return [];
  final result = <List<int>>[];
  int time(String s, {bool end = false}) {
    final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(s.trim());
    if (match == null) throw const FormatException('Use HH:mm');
    final h = int.parse(match[1]!), m = int.parse(match[2]!);
    if (m > 59 || h > 24 || h == 24 && (!end || m != 0)) {
      throw const FormatException('Invalid time');
    }
    return h * 60 + m;
  }

  for (final part in input.split(',')) {
    final pair = part.split('-');
    if (pair.length != 2) throw const FormatException('Use start-end');
    final a = time(pair[0]), b = time(pair[1], end: true);
    if (a >= b ||
        result.isNotEmpty && a < result.last[1] ||
        result.length >= 12) {
      throw const FormatException('Invalid or overlapping windows');
    }
    result.add([a, b]);
  }
  return result;
}

Map<String, List<List<int>>> parseHolidayClosures(String input) {
  final result = <String, List<List<int>>>{};
  for (final raw in input.split(',')) {
    final date = raw.trim();
    if (date.isEmpty) continue;
    final parsed = DateTime.tryParse(date);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        parsed == null ||
        parsed.toIso8601String().substring(0, 10) != date ||
        result.containsKey(date) ||
        result.length >= 366) {
      throw const FormatException('Use distinct YYYY-MM-DD closure dates');
    }
    result[date] = [];
  }
  return result;
}

class SupplierAvailabilityView extends StatefulWidget {
  const SupplierAvailabilityView(
      {super.key,
      required this.repository,
      required this.supplierId,
      required this.coverage,
      this.pendingStore});
  final SupplierDeliveryRepository repository;
  final String supplierId;
  final List<SupplierCoverage> coverage;
  final AvailabilityPendingStore? pendingStore;
  @override
  State<SupplierAvailabilityView> createState() =>
      _SupplierAvailabilityViewState();
}

class _SupplierAvailabilityViewState extends State<SupplierAvailabilityView> {
  final hours = List.generate(7, (_) => TextEditingController());
  final holidays = TextEditingController();
  final quantity = TextEditingController(),
      dispatchMin = TextEditingController(),
      dispatchMax = TextEditingController(),
      transitMin = TextEditingController(),
      transitMax = TextEditingController();
  List<CatalogListing> listings = [];
  List<Map<String, dynamic>> rows = [];
  String kind = 'schedules';
  String? listing, rate, error, notice;
  DateTime? from, until;
  int? nextPage;
  int generation = 0;
  bool loading = true, busy = false, uncertain = false;
  bool retrySupported = false, historyVerified = false;
  bool get canEdit => !busy && !uncertain;
  bool get canSubmit =>
      historyVerified &&
      retrySupported &&
      storageVerified &&
      !loading &&
      canEdit;
  String? pendingKey, storageKey;
  DateTime? pendingCreated;
  bool storageVerified = true;
  Map<String, Object?>? pendingBody;

  @override
  void initState() {
    super.initState();
    unawaited(restorePending());
  }

  Future<void> restorePending() async {
    final store = widget.pendingStore;
    if (store != null) {
      try {
        storageKey = store.key(widget.supplierId);
        final saved = await store.read(storageKey!);
        if (!mounted) return;
        if (saved != null) {
          final savedKind = saved['kind'];
          if (!['schedules', 'slas'].contains(savedKind) ||
              saved['key'] is! String ||
              saved['body'] is! Map ||
              saved['createdAt'] is! String) {
            throw const FormatException('Invalid saved revision');
          }
          kind = savedKind as String;
          pendingKey = saved['key'] as String;
          pendingBody = Map<String, Object?>.from(saved['body'] as Map);
          pendingCreated = DateTime.parse(saved['createdAt'] as String);
          uncertain = true;
        }
      } catch (_) {
        storageVerified = false;
      }
    }
    if (mounted) await load();
  }

  @override
  void dispose() {
    generation++;
    for (final c in [
      ...hours,
      holidays,
      quantity,
      dispatchMin,
      dispatchMax,
      transitMin,
      transitMax
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    if (more && (loading || nextPage == null)) return;
    final ticket = ++generation, page = more ? nextPage! : 0;
    setState(() {
      loading = true;
      error = null;
      if (!more) {
        historyVerified = false;
        rows = [];
        nextPage = null;
      }
    });
    try {
      final supported = await widget.repository.supportsAvailabilityRetry();
      final data =
          await widget.repository.availability(widget.supplierId, kind, page);
      final offers = kind == 'slas'
          ? await SupplierCatalogRepository(widget.repository.client)
              .approvedListings(widget.supplierId)
          : <CatalogListing>[];
      if (!mounted || ticket != generation) return;
      setState(() {
        rows = [
          ...rows,
          ...(data['items'] as List<Map<String, dynamic>>)
              .where((r) => !rows.any((x) => x['id'] == r['id']))
        ];
        retrySupported = supported;
        historyVerified = true;
        nextPage = data['nextPage'] as int?;
        listings = offers
            .where((x) => x.active && x.status == CatalogListingStatus.approved)
            .toList();
      });
    } catch (_) {
      if (mounted && ticket == generation) {
        setState(() => error = 'Could not verify availability revisions.');
      }
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  String utc(DateTime value) => value.toUtc().toIso8601String();
  int minutes(TextEditingController c) {
    final value = int.tryParse(c.text.trim());
    if (value == null || value < 0 || value > 43200) {
      throw const FormatException('Invalid minutes');
    }
    return value;
  }

  Future<void> pickDate(bool start) async {
    final today = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: today,
        firstDate: today,
        lastDate: today.add(const Duration(days: 365)));
    if (!mounted || d == null) return;
    // Dates represent midnight IST independently of device timezone.
    final value = DateTime.utc(d.year, d.month, d.day)
        .subtract(const Duration(hours: 5, minutes: 30));
    setState(() {
      if (start) {
        from = value;
      } else {
        until = value;
      }
    });
  }

  Future<void> save() async {
    if (!canSubmit) return;
    Map<String, Object?> body;
    try {
      if (kind == 'schedules') {
        body = {
          'weeklyHours': hours.map((c) => parseOpeningWindows(c.text)).toList(),
          'exceptions': parseHolidayClosures(holidays.text)
        };
      } else {
        final dm = minutes(dispatchMin),
            dx = minutes(dispatchMax),
            tm = minutes(transitMin),
            tx = minutes(transitMax);
        if (listing == null ||
            rate == null ||
            from == null ||
            until == null ||
            !until!.isAfter(from!) ||
            !until!.isAfter(DateTime.now()) ||
            dx < dm ||
            tx < tm ||
            dx + tx == 0) {
          throw const FormatException('Invalid delivery range');
        }
        body = {
          'listingId': listing,
          'rateId': rate,
          'maxQuantity': catalogQty(quantity.text.trim()),
          'dispatchMinMinutes': dm,
          'dispatchMaxMinutes': dx,
          'transitMinMinutes': tm,
          'transitMaxMinutes': tx,
          'validFrom': utc(from!),
          'validUntil': utc(until!)
        };
      }
    } catch (_) {
      setState(() =>
          error = 'Check time windows, dates, quantities and delivery ranges.');
      return;
    }
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
                title: const Text('Submit revision for review?'),
                content: const Text(
                    'Existing approved promises stay in effect until a new revision is approved.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(d, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(d, true),
                      child: const Text('Submit'))
                ]));
    if (!mounted || ok != true || !canSubmit) return;
    final random = Random.secure();
    pendingKey =
        'availability-${List.generate(24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    pendingBody = body;
    pendingCreated = DateTime.now().toUtc();
    await submitPending();
  }

  Future<void> submitPending() async {
    if (busy || pendingBody == null || pendingKey == null) return;
    final wasUncertain = uncertain;
    if (wasUncertain && !retrySupported) return;
    if (pendingCreated != null &&
        DateTime.now().difference(pendingCreated!) >= const Duration(days: 6)) {
      setState(() => error =
          'This saved revision is too old to retry safely. Contact support to check its review history.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final store = widget.pendingStore;
      if (store != null) {
        if (storageKey == null || store.key(widget.supplierId) != storageKey) {
          throw StateError('Account changed');
        }
        await store.write(storageKey!, {
          'kind': kind,
          'key': pendingKey,
          'body': pendingBody,
          'createdAt': pendingCreated!.toIso8601String()
        });
      }
      await widget.repository.submitAvailability(
          widget.supplierId, kind, pendingBody!, pendingKey!);
      if (widget.pendingStore != null && storageKey != null) {
        await widget.pendingStore!.clear(storageKey!);
      }
      if (!mounted) return;
      setState(() {
        pendingBody = null;
        pendingKey = null;
        uncertain = false;
        notice = 'Revision submitted for approval.';
      });
      await load();
    } on SupplierV21Exception catch (e) {
      if (!mounted) return;
      final rejected = !wasUncertain &&
          [
            SupplierV21Problem.validation,
            SupplierV21Problem.conflict,
            SupplierV21Problem.precondition,
            SupplierV21Problem.forbidden,
            SupplierV21Problem.authentication,
            SupplierV21Problem.notFound,
            SupplierV21Problem.rateLimited,
          ].contains(e.problem);
      if (rejected && widget.pendingStore != null && storageKey != null) {
        try {
          await widget.pendingStore!.clear(storageKey!);
        } catch (_) {
          if (mounted) setState(() => uncertain = true);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        uncertain = !rejected;
        if (rejected) {
          pendingBody = null;
          pendingKey = null;
        }
        error = rejected
            ? 'Revision rejected. Check the details or your permissions and try again.'
            : retrySupported
                ? 'Submission not confirmed. Retry the same revision safely.'
                : 'Submission not confirmed. Refresh history before leaving this screen.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          uncertain = true;
          error = retrySupported
              ? 'Submission not confirmed. Retry the same revision safely.'
              : 'Submission not confirmed. Refresh history before leaving this screen.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String label, TextEditingController c, {bool numeric = false}) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
              controller: c,
              enabled: !busy && !uncertain,
              keyboardType: numeric ? TextInputType.number : TextInputType.text,
              decoration: InputDecoration(labelText: label)));
  String clockText(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> addHours(int day) async {
    if (!canEdit) return;
    final start = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
      helpText: 'Choose opening time (IST)',
    );
    if (!mounted || !canEdit || start == null) return;
    final end = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 18, minute: 0),
      helpText: 'Choose closing time (midnight means end of day)',
    );
    if (!mounted || !canEdit || end == null) return;
    final startMinutes = start.hour * 60 + start.minute;
    final endMinutes =
        end.hour == 0 && end.minute == 0 ? 1440 : end.hour * 60 + end.minute;
    try {
      final intervals = [
        ...parseOpeningWindows(hours[day].text),
        [startMinutes, endMinutes],
      ]..sort((a, b) => a.first.compareTo(b.first));
      final value = intervals
          .map((w) => '${clockText(w.first)}-${clockText(w.last)}')
          .join(', ');
      parseOpeningWindows(value);
      setState(() {
        hours[day].text = value;
        error = null;
      });
    } on FormatException {
      setState(() => error =
          'Choose non-overlapping shop hours with closing after opening.');
    }
  }

  Future<void> addHoliday() async {
    if (!canEdit) return;
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Choose a day the shop is closed',
    );
    if (!mounted || !canEdit || selected == null) return;
    try {
      final dates = parseHolidayClosures(holidays.text).keys.toSet();
      dates.add(selected.toIso8601String().substring(0, 10));
      final sorted = dates.toList()..sort();
      final value = sorted.join(', ');
      parseHolidayClosures(value);
      setState(() {
        holidays.text = value;
        error = null;
      });
    } on FormatException {
      setState(() => error = 'Review the selected closure dates.');
    }
  }

  String displayDate(DateTime? d) => d == null
      ? 'Choose date'
      : d
          .toUtc()
          .add(const Duration(hours: 5, minutes: 30))
          .toIso8601String()
          .substring(0, 10);
  Future<void> closeView() async {
    if (busy) return;
    if (uncertain) {
      final leave = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
                  title: const Text('Leave unconfirmed submission?'),
                  content: const Text(
                      'The revision may already exist. Your saved request can be reopened and retried safely on this device.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: const Text('Stay')),
                    FilledButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: const Text('Leave'))
                  ]));
      if (!mounted || leave != true || busy) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: canEdit, child: buildForm(context));

  Widget buildForm(BuildContext context) => SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          Expanded(
              child: Text('Availability and delivery promises',
                  style: Theme.of(context).textTheme.titleLarge)),
          IconButton(
              tooltip: context.splyzo.close,
              onPressed: busy ? null : () => unawaited(closeView()),
              icon: const Icon(Icons.close))
        ]),
        const Text(
            'Stock remains managed in Inventory. Opening hours and delivery estimates require admin approval. All dates and times are IST.'),
        SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'schedules', label: Text('Shop hours')),
              ButtonSegment(value: 'slas', label: Text('Delivery ETA'))
            ],
            selected: {
              kind
            },
            onSelectionChanged: busy || uncertain
                ? null
                : (v) {
                    setState(() {
                      kind = v.first;
                      notice = null;
                    });
                    unawaited(load());
                  }),
        const SizedBox(height: 12),
        if (kind == 'schedules') ...[
          const Text(
              'Choose the shop’s opening and closing times. Add more than one interval for breaks. Blank means closed.'),
          for (var i = 0; i < 7; i++) ...[
            field(
                [
                  'Monday',
                  'Tuesday',
                  'Wednesday',
                  'Thursday',
                  'Friday',
                  'Saturday',
                  'Sunday'
                ][i],
                hours[i]),
            Wrap(children: [
              TextButton.icon(
                onPressed: canEdit ? () => unawaited(addHours(i)) : null,
                icon: const Icon(Icons.schedule),
                label: const Text('Add opening hours'),
              ),
              TextButton(
                onPressed:
                    canEdit ? () => setState(() => hours[i].clear()) : null,
                child: const Text('Closed all day'),
              ),
            ]),
          ],
          field('Holiday closures', holidays),
          Wrap(children: [
            TextButton.icon(
              onPressed: canEdit ? () => unawaited(addHoliday()) : null,
              icon: const Icon(Icons.calendar_today_outlined),
              label: const Text('Add closure date'),
            ),
            TextButton(
              onPressed:
                  canEdit ? () => setState(() => holidays.clear()) : null,
              child: const Text('Clear closure dates'),
            ),
          ]),
        ] else ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Approved offer'),
            subtitle: Text(listings
                    .where((x) => x.id == listing)
                    .map((x) =>
                        '${x.productName ?? x.sku} · ${x.sku} · ${x.unitCode}')
                    .firstOrNull ??
                'Choose an approved material offer'),
            trailing: const Icon(Icons.search),
            onTap: !canEdit || loading
                ? null
                : () async {
                    final selected = await showModalBottomSheet<String>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => CatalogSearchSheet(
                        title: 'Search approved offers',
                        selected: listing,
                        options: [
                          for (final x in listings)
                            CatalogSearchOption(x.id,
                                '${x.productName ?? x.sku} · ${x.sku} · ${x.unitCode}'),
                        ],
                      ),
                    );
                    if (mounted &&
                        canEdit &&
                        selected != null &&
                        listings.any((x) => x.id == selected)) {
                      setState(() => listing = selected);
                    }
                  },
          ),
          DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: widget.coverage
                      .where((x) => x.active)
                      .expand((x) => x.rates)
                      .any((x) => x.id == rate)
                  ? rate
                  : null,
              decoration:
                  const InputDecoration(labelText: 'Active delivery rate'),
              items: [
                for (final area in widget.coverage.where((x) => x.active))
                  for (final r in area.rates)
                    DropdownMenuItem(
                        value: r.id,
                        child: Text(area.areaName,
                            overflow: TextOverflow.ellipsis))
              ],
              onChanged: canEdit ? (v) => setState(() => rate = v) : null),
          field('Maximum serviceable quantity', quantity, numeric: true),
          field('Dispatch minimum minutes', dispatchMin, numeric: true),
          field('Dispatch maximum minutes', dispatchMax, numeric: true),
          field('Transit minimum minutes', transitMin, numeric: true),
          field('Transit maximum minutes', transitMax, numeric: true),
          OutlinedButton(
              onPressed: canEdit ? () => unawaited(pickDate(true)) : null,
              child: Text('Valid from: ${displayDate(from)}')),
          OutlinedButton(
              onPressed: canEdit ? () => unawaited(pickDate(false)) : null,
              child: Text('Valid until: ${displayDate(until)}')),
        ],
        if (error != null)
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (notice != null) Text(notice!),
        if (!storageVerified)
          const Text(
              'Could not verify saved revisions on this device. Reopen this screen before submitting.'),
        if (uncertain && pendingBody != null)
          const Text(
              'An earlier revision is awaiting confirmation. Retry the same saved request; do not enter another one.'),
        if (!loading && historyVerified && !retrySupported)
          const Text(
              'This server does not support safe revision submission. History is read-only.'),
        FilledButton(
            onPressed: canSubmit ? () => unawaited(save()) : null,
            child: const Text('Submit availability revision')),
        OutlinedButton(
          onPressed: busy || loading ? null : () => unawaited(load()),
          child: const Text('Refresh review history'),
        ),
        if (uncertain && retrySupported)
          OutlinedButton(
            onPressed:
                busy || loading ? null : () => unawaited(submitPending()),
            child: const Text('Retry same revision'),
          ),
        if (loading || busy) const BuildToLoadingBar(),
        if (!loading && historyVerified && rows.isEmpty)
          const Text('No revisions recorded.'),
        for (final row in rows)
          Card(
              child: ListTile(
                  title: Text(
                      'Revision ${row['revision']} · ${row['reviewStatus']}'),
                  subtitle: Text(kind == 'schedules'
                      ? 'Effective: ${row['effectiveFrom'] ?? 'Awaiting review'}'
                      : 'Maximum ${row['maxQuantity']} ${row['saleUnitCode']} · Dispatch ${row['dispatchMinMinutes']}–${row['dispatchMaxMinutes']} min · Transit ${row['transitMinMinutes']}–${row['transitMaxMinutes']} min'))),
        if (nextPage != null)
          OutlinedButton(
              onPressed:
                  busy || loading ? null : () => unawaited(load(more: true)),
              child: const Text('Load more revisions')),
      ]));
}
