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
  const SupplierAvailabilityView({
    super.key,
    required this.repository,
    required this.supplierId,
    required this.coverage,
    this.pendingStore,
  });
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
      transitMax,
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
      final data = await widget.repository.availability(
        widget.supplierId,
        kind,
        page,
      );
      final offers = kind == 'slas'
          ? await SupplierCatalogRepository(
              widget.repository.client,
            ).approvedListings(widget.supplierId)
          : <CatalogListing>[];
      if (!mounted || ticket != generation) return;
      setState(() {
        rows = [
          ...rows,
          ...(data['items'] as List<Map<String, dynamic>>).where(
            (r) => !rows.any((x) => x['id'] == r['id']),
          ),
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
        setState(
          () => error = context.splyzo.couldNotVerifyAvailabilityRevisions,
        );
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
      lastDate: today.add(const Duration(days: 365)),
    );
    if (!mounted || d == null) return;
    // Dates represent midnight IST independently of device timezone.
    final value = DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).subtract(const Duration(hours: 5, minutes: 30));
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
          'exceptions': parseHolidayClosures(holidays.text),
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
          'validUntil': utc(until!),
        };
      }
    } catch (_) {
      setState(
        () => error = context.splyzo.checkTimeWindowsDatesQuantitiesAndDelivery,
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.splyzo.submitRevisionForReview),
        content: Text(context.splyzo.existingApprovedPromisesStayInEffectUntil),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(context.splyzo.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(context.splyzo.submit),
          ),
        ],
      ),
    );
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
      setState(() => error = context.splyzo.thisSavedRevisionIsTooOldTo);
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
          'createdAt': pendingCreated!.toIso8601String(),
        });
      }
      await widget.repository.submitAvailability(
        widget.supplierId,
        kind,
        pendingBody!,
        pendingKey!,
      );
      if (widget.pendingStore != null && storageKey != null) {
        await widget.pendingStore!.clear(storageKey!);
      }
      if (!mounted) return;
      setState(() {
        pendingBody = null;
        pendingKey = null;
        uncertain = false;
        notice = context.splyzo.revisionSubmittedForApproval;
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
            ? SplyzoLanguageScope.of(
                context,
              ).revisionRejectedCheckDetailsPermissionsTry
            : retrySupported
                ? SplyzoLanguageScope.of(
                    context,
                  ).submissionConfirmedRetrySameRevisionSafely
                : SplyzoLanguageScope.of(
                    context,
                  ).submissionConfirmedRefreshHistoryLeavingScreen;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          uncertain = true;
          error = retrySupported
              ? SplyzoLanguageScope.of(
                  context,
                ).submissionConfirmedRetrySameRevisionSafely
              : SplyzoLanguageScope.of(
                  context,
                ).submissionConfirmedRefreshHistoryLeavingScreen;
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
          decoration: InputDecoration(labelText: label),
        ),
      );
  String clockText(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> addHours(int day) async {
    if (!canEdit) return;
    final start = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
      helpText: SplyzoLanguageScope.of(context).chooseOpeningTime,
    );
    if (!mounted || !canEdit || start == null) return;
    final end = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 18, minute: 0),
      helpText: SplyzoLanguageScope.of(context).chooseClosingTime,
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
      setState(
        () => error = context.splyzo.chooseNonOverlappingShopHoursWithClosing,
      );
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
      helpText: SplyzoLanguageScope.of(context).chooseClosedDay,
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
      setState(() => error = context.splyzo.reviewSelectedClosureDates);
    }
  }

  String displayDate(DateTime? d) => d == null
      ? SplyzoLanguageScope.of(context).chooseDate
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
          title: Text(context.splyzo.leaveUnconfirmedSubmission),
          content: Text(context.splyzo.revisionMayAlreadyExistYourSavedRequest),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: Text(context.splyzo.stay),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: Text(context.splyzo.leave),
            ),
          ],
        ),
      );
      if (!mounted || leave != true || busy) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: canEdit, child: buildForm(context));

  Widget buildForm(BuildContext context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.splyzo.availabilityAndDeliveryPromises,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: context.splyzo.close,
                  onPressed: busy ? null : () => unawaited(closeView()),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(context.splyzo.stockRemainsManagedInInventoryOpeningHours),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'schedules',
                  label: Text(SplyzoLanguageScope.of(context).shopHours),
                ),
                ButtonSegment(
                  value: 'slas',
                  label: Text(SplyzoLanguageScope.of(context).deliveryETA),
                ),
              ],
              selected: {kind},
              onSelectionChanged: busy || uncertain
                  ? null
                  : (v) {
                      setState(() {
                        kind = v.first;
                        notice = null;
                      });
                      unawaited(load());
                    },
            ),
            const SizedBox(height: 12),
            if (kind == 'schedules') ...[
              Text(
                SplyzoLanguageScope.of(context).chooseShopSOpeningClosingTimes,
              ),
              for (var i = 0; i < 7; i++) ...[
                field(
                  SplyzoLanguageScope.of(context).weekdayName(i),
                  hours[i],
                ),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: canEdit ? () => unawaited(addHours(i)) : null,
                      icon: const Icon(Icons.schedule),
                      label: Text(
                        SplyzoLanguageScope.of(context).addOpeningHours,
                      ),
                    ),
                    TextButton(
                      onPressed: canEdit
                          ? () => setState(() => hours[i].clear())
                          : null,
                      child: Text(SplyzoLanguageScope.of(context).closedDay),
                    ),
                  ],
                ),
              ],
              field(SplyzoLanguageScope.of(context).holidayClosures, holidays),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: canEdit ? () => unawaited(addHoliday()) : null,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      SplyzoLanguageScope.of(context).addClosureDate,
                    ),
                  ),
                  TextButton(
                    onPressed:
                        canEdit ? () => setState(() => holidays.clear()) : null,
                    child: Text(
                      SplyzoLanguageScope.of(context).clearClosureDates,
                    ),
                  ),
                ],
              ),
            ] else ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(SplyzoLanguageScope.of(context).approvedOffer),
                subtitle: Text(
                  listings
                          .where((x) => x.id == listing)
                          .map(
                            (x) =>
                                '${x.productName ?? x.sku} · ${x.sku} · ${x.unitCode}',
                          )
                          .firstOrNull ??
                      SplyzoLanguageScope.of(context)
                          .chooseApprovedMaterialOffer,
                ),
                trailing: const Icon(Icons.search),
                onTap: !canEdit || loading
                    ? null
                    : () async {
                        final selected = await showModalBottomSheet<String>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => CatalogSearchSheet(
                            title: SplyzoLanguageScope.of(
                              context,
                            ).searchApprovedOffers,
                            selected: listing,
                            options: [
                              for (final x in listings)
                                CatalogSearchOption(
                                  x.id,
                                  '${x.productName ?? x.sku} · ${x.sku} · ${x.unitCode}',
                                ),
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
                decoration: InputDecoration(
                  labelText: SplyzoLanguageScope.of(context).activeDeliveryRate,
                ),
                items: [
                  for (final area in widget.coverage.where((x) => x.active))
                    for (final r in area.rates)
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(area.areaName,
                            overflow: TextOverflow.ellipsis),
                      ),
                ],
                onChanged: canEdit ? (v) => setState(() => rate = v) : null,
              ),
              field(SplyzoLanguageScope.of(context).maximumServiceableQuantity,
                  quantity,
                  numeric: true),
              field(SplyzoLanguageScope.of(context).dispatchMinimumMinutes,
                  dispatchMin,
                  numeric: true),
              field(SplyzoLanguageScope.of(context).dispatchMaximumMinutes,
                  dispatchMax,
                  numeric: true),
              field(SplyzoLanguageScope.of(context).transitMinimumMinutes,
                  transitMin,
                  numeric: true),
              field(SplyzoLanguageScope.of(context).transitMaximumMinutes,
                  transitMax,
                  numeric: true),
              OutlinedButton(
                onPressed: canEdit ? () => unawaited(pickDate(true)) : null,
                child: Text(
                  SplyzoLanguageScope.of(context).validLine(displayDate(from)),
                ),
              ),
              OutlinedButton(
                onPressed: canEdit ? () => unawaited(pickDate(false)) : null,
                child: Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).validUntilLine2(displayDate(until)),
                ),
              ),
            ],
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (notice != null) Text(notice!),
            if (!storageVerified)
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).couldVerifySavedRevisionsDeviceReopen,
              ),
            if (uncertain && pendingBody != null)
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).earlierRevisionAwaitingConfirmationRetrySame,
              ),
            if (!loading && historyVerified && !retrySupported)
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).serverSupportSafeRevisionSubmissionHistory,
              ),
            FilledButton(
              onPressed: canSubmit ? () => unawaited(save()) : null,
              child: Text(
                SplyzoLanguageScope.of(context).submitAvailabilityRevision,
              ),
            ),
            OutlinedButton(
              onPressed: busy || loading ? null : () => unawaited(load()),
              child: Text(
                SplyzoLanguageScope.of(context).refreshReviewHistory,
              ),
            ),
            if (uncertain && retrySupported)
              OutlinedButton(
                onPressed:
                    busy || loading ? null : () => unawaited(submitPending()),
                child: Text(
                  SplyzoLanguageScope.of(context).retrySameRevision,
                ),
              ),
            if (loading || busy) const BuildToLoadingBar(),
            if (!loading && historyVerified && rows.isEmpty)
              Text(SplyzoLanguageScope.of(context).revisionsRecorded),
            for (final row in rows)
              Card(
                child: ListTile(
                  title: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).revisionLine(row['revision'], row['reviewStatus']),
                  ),
                  subtitle: Text(
                    kind == 'schedules'
                        ? SplyzoLanguageScope.of(context).effectiveLine(
                            row['effectiveFrom'] ??
                                SplyzoLanguageScope.of(context).awaitingReview,
                          )
                        : SplyzoLanguageScope.of(
                            context,
                          ).maximumDispatchMinTransitMinLine(
                            row['maxQuantity'],
                            row['saleUnitCode'],
                            row['dispatchMinMinutes'],
                            row['dispatchMaxMinutes'],
                            row['transitMinMinutes'],
                            row['transitMaxMinutes'],
                          ),
                  ),
                ),
              ),
            if (nextPage != null)
              OutlinedButton(
                onPressed:
                    busy || loading ? null : () => unawaited(load(more: true)),
                child: Text(
                  SplyzoLanguageScope.of(context).loadMoreRevisions,
                ),
              ),
          ],
        ),
      );
}
