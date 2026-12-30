import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_delivery_models.dart';
import 'supplier_delivery_repository.dart';
import 'supplier_availability_view.dart';
import 'supplier_checkout_requests_view.dart';

/// Admin-authored service areas only. Supplier prices are quoted by the
/// backend again at checkout; this screen never promises final freight.
class SupplierDeliveryView extends StatefulWidget {
  const SupplierDeliveryView({
    super.key,
    required this.supplierId,
    required this.repository,
    required this.canWrite,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierDeliveryRepository repository;
  final bool canWrite;
  final VoidCallback? onRecheckAccess;

  @override
  State<SupplierDeliveryView> createState() => _SupplierDeliveryViewState();
}

class _SupplierDeliveryViewState extends State<SupplierDeliveryView> {
  List<SupplierCoverage> coverage = const [];
  List<SupplierCity> cities = const [];
  String? error;
  bool loading = true;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierDeliveryView old) {
    super.didUpdateWidget(old);
    if (widget.supplierId != old.supplierId ||
        widget.canWrite != old.canWrite ||
        widget.repository != old.repository) {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> refresh() async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
      coverage = const [];
      cities = const [];
    });
    try {
      final result = await Future.wait<Object>([
        widget.repository.coverage(widget.supplierId),
        widget.repository.cities(),
      ]);
      if (!mounted || ticket != generation) return;
      setState(() {
        coverage = result[0] as List<SupplierCoverage>;
        cities = result[1] as List<SupplierCity>;
        loading = false;
      });
    } catch (e) {
      if (!mounted || ticket != generation) return;
      setState(() {
        loading = false;
        error = switch (e) {
          SupplierV21Exception(problem: SupplierV21Problem.authentication) =>
            context.splyzo.sessionExpiredBody,
          SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
          SupplierV21Exception(
            problem: SupplierV21Problem.notFound,
          ) =>
            context.splyzo.yourAccountAccessHasChangedCheckAccess,
          _ => context.splyzo.couldNotLoadYourDeliveryAreasTry,
        };
      });
    }
  }

  Future<void> mutate(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) await refresh();
    } catch (e) {
      if (!mounted) return;
      final message = switch (e) {
        SupplierV21Exception(problem: SupplierV21Problem.network) =>
          context.splyzo.networkOutcomeIsUncertainRefreshCoverageBefore,
        SupplierV21Exception(problem: SupplierV21Problem.conflict) =>
          context.splyzo.areaSettingsChangedRefreshAndTryAgain,
        SupplierV21Exception(problem: SupplierV21Problem.forbidden) ||
        SupplierV21Exception(
          problem: SupplierV21Problem.notFound,
        ) =>
          context.splyzo.yourSupplierPermissionChangedRecheckAccess,
        FormatException() =>
          context.splyzo.checkExactRupeeAmountsAndSelectedArea,
        _ => SplyzoLanguageScope.of(
            context,
          ).settingsWereConfirmedRefreshTryingAgain,
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await refresh();
    }
  }

  Future<void> chooseArea() async {
    if (!widget.canWrite) return;
    if (cities.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            SplyzoLanguageScope.of(
              context,
            ).serviceableCitiesAvailableContactSplyzoAdmin,
          ),
        ),
      );
      return;
    }
    String cityId = cities.first.id;
    String? selected;
    Future<List<SupplierArea>> future = widget.repository.areas(cityId);
    final minimum = TextEditingController(text: '0');
    var saving = false;
    String? note;
    try {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheet) => StatefulBuilder(
          builder: (sheet, change) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.viewInsetsOf(sheet).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SplyzoLanguageScope.of(context).addDeliveryArea,
                    style: Theme.of(sheet).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).chooseCityDeliveryAreaApprovedSplyzo,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: cityId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).city,
                    ),
                    items: cities
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text('${c.name} • ${c.stateCode}'),
                          ),
                        )
                        .toList(),
                    onChanged: saving
                        ? null
                        : (value) {
                            if (value == null) return;
                            change(() {
                              cityId = value;
                              selected = null;
                              future = widget.repository.areas(cityId);
                            });
                          },
                  ),
                  const SizedBox(height: 14),
                  FutureBuilder<List<SupplierArea>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).couldVerifyActiveAreas,
                        );
                      }
                      if (!snapshot.hasData) {
                        return const BuildToLoadingBar();
                      }
                      final areas = snapshot.data!;
                      if (areas.isEmpty) {
                        return Text(
                          SplyzoLanguageScope.of(context).activeSplyzoAreasCity,
                        );
                      }
                      return DropdownButtonFormField<String>(
                        key: ValueKey(cityId),
                        initialValue: selected,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: SplyzoLanguageScope.of(
                            context,
                          ).approvedArea,
                        ),
                        items: areas
                            .map(
                              (area) => DropdownMenuItem(
                                value: area.id,
                                child: Text(
                                  SplyzoLanguageScope.of(
                                    context,
                                  ).pinsLine(area.name, area.pins.length),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (value) => change(() => selected = value),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: minimum,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(
                        context,
                      ).minimumOrderAmount2,
                      helperText: SplyzoLanguageScope.of(context).eG,
                    ),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      note!,
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                  ],
                  const SizedBox(height: 18),
                  BuildToPrimaryButton(
                    label: SplyzoLanguageScope.of(context).startDeliveringHere,
                    busy: saving,
                    onPressed: selected == null
                        ? null
                        : () async {
                            change(() {
                              saving = true;
                              note = null;
                            });
                            try {
                              await widget.repository.setCoverage(
                                supplierId: widget.supplierId,
                                areaId: selected!,
                                active: true,
                                minimumPaise: deliveryRupeesToPaise(
                                  minimum.text.trim(),
                                ),
                              );
                              if (sheet.mounted) Navigator.pop(sheet, true);
                            } catch (_) {
                              if (sheet.mounted) {
                                change(() {
                                  note = SplyzoLanguageScope.of(sheet)
                                      .cannotConfirmCoverage;
                                  saving = false;
                                });
                              }
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (saved == true && mounted) await refresh();
    } finally {
      minimum.dispose();
    }
  }

  Future<void> editMinimum(SupplierCoverage item) async {
    final controller = TextEditingController(
      text: catalogRupeesFromPaise(item.minimumPaise),
    );
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(context.splyzo.minimumOrderAmount),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: SplyzoLanguageScope.of(context).minimum,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(context.splyzo.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(context.splyzo.saveMinimum),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await mutate(
        () => widget.repository.setCoverage(
          supplierId: widget.supplierId,
          areaId: item.areaId,
          active: item.active,
          minimumPaise: deliveryRupeesToPaise(controller.text.trim()),
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> toggle(SupplierCoverage item) async {
    final next = !item.active;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          next
              ? SplyzoLanguageScope.of(context).enableArea
              : SplyzoLanguageScope.of(context).disableArea,
        ),
        content: Text(
          next
              ? SplyzoLanguageScope.of(
                  context,
                ).enableSupplierCoverageLine(item.areaName)
              : SplyzoLanguageScope.of(
                  context,
                ).stopOfferingNewDeliveriesLine(item.areaName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.splyzo.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              next
                  ? SplyzoLanguageScope.of(context).enable
                  : SplyzoLanguageScope.of(context).disable,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await mutate(
      () => widget.repository.setCoverage(
        supplierId: widget.supplierId,
        areaId: item.areaId,
        active: next,
        minimumPaise: item.minimumPaise,
      ),
    );
  }

  Future<void> freightRate(SupplierCoverage item) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.9,
        child: _FreightRateEditor(
          supplierId: widget.supplierId,
          areaId: item.areaId,
          repository: widget.repository,
        ),
      ),
    );
    if (mounted && saved == true) await refresh();
  }

  Future<void> flatRate(SupplierCoverage item) async {
    if (!item.active) return;
    final current = item.rates.isEmpty ? null : item.rates.single;
    final base = TextEditingController(
      text: current == null ? '0' : catalogRupeesFromPaise(current.basePaise),
    );
    final handling = TextEditingController(
      text:
          current == null ? '0' : catalogRupeesFromPaise(current.handlingPaise),
    );
    final freeAbove = TextEditingController(
      text: current?.freeAbovePaise == null
          ? ''
          : catalogRupeesFromPaise(current!.freeAbovePaise!),
    );
    bool saving = false;
    String? note;
    try {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheet) => StatefulBuilder(
          builder: (sheet, change) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.viewInsetsOf(sheet).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    SplyzoLanguageScope.of(context).flatDeliveryFee,
                    style: Theme.of(sheet).textTheme.headlineSmall,
                  ),
                  Text(
                    item.areaName,
                    style: Theme.of(sheet).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).freightRevalidatedCheckoutDistanceWeightPricing,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: base,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).baseFreight,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: handling,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(context).handlingFee,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: freeAbove,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: SplyzoLanguageScope.of(
                        context,
                      ).freeDeliveryAboveOptional,
                    ),
                  ),
                  if (note != null)
                    Text(
                      note!,
                      style: const TextStyle(color: BuildToPalette.danger),
                    ),
                  const SizedBox(height: 18),
                  BuildToPrimaryButton(
                    label: SplyzoLanguageScope.of(context).saveFlatFreight,
                    busy: saving,
                    onPressed: () async {
                      change(() {
                        saving = true;
                        note = null;
                      });
                      try {
                        await widget.repository.configureFlatRate(
                          supplierId: widget.supplierId,
                          areaId: item.areaId,
                          baseFeePaise: deliveryRupeesToPaise(base.text.trim()),
                          handlingFeePaise: deliveryRupeesToPaise(
                            handling.text.trim(),
                          ),
                          freeAbovePaise: freeAbove.text.trim().isEmpty
                              ? null
                              : deliveryRupeesToPaise(freeAbove.text.trim()),
                        );
                        if (sheet.mounted) Navigator.pop(sheet, true);
                      } catch (_) {
                        if (sheet.mounted) {
                          change(() {
                            note =
                                SplyzoLanguageScope.of(sheet).cannotConfirmRate;
                            saving = false;
                          });
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (saved == true && mounted) await refresh();
    } finally {
      base.dispose();
      handling.dispose();
      freeAbove.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          BuildToSkeleton(height: 150),
          SizedBox(height: 15),
          BuildToSkeleton(),
          SizedBox(height: 15),
          BuildToSkeleton(),
        ],
      );
    }
    if (error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).deliverySettingsUnavailable,
            message: error!,
            actionLabel: SplyzoLanguageScope.of(context).retry,
            onAction: () => unawaited(refresh()),
          ),
          if (widget.onRecheckAccess != null)
            OutlinedButton(
              onPressed: widget.onRecheckAccess,
              child: Text(
                SplyzoLanguageScope.of(context).recheckSupplierAccess,
              ),
            ),
        ],
      );
    }
    final activeCount = coverage.where((a) => a.active).length;
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-delivery-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  SplyzoLanguageScope.of(context).deliveryCoverage,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                tooltip: context.splyzo.refresh,
                onPressed: () => unawaited(refresh()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          BuildToCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.local_shipping_outlined,
                  color: BuildToPalette.navy,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).activeAreasLine(activeCount),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).customersSeeFinalDeliveryChargeCheckout,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (widget.canWrite)
            BuildToPrimaryButton(
              label: SplyzoLanguageScope.of(context).addDeliveryArea,
              icon: Icons.add_location_alt_outlined,
              onPressed: cities.isEmpty ? null : () => unawaited(chooseArea()),
            ),
          if (widget.canWrite) const SizedBox(height: 10),
          if (widget.canWrite)
            OutlinedButton.icon(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                isScrollControlled: true,
                isDismissible: false,
                enableDrag: false,
                builder: (_) => FractionallySizedBox(
                  heightFactor: .94,
                  child: SupplierAvailabilityView(
                    repository: widget.repository,
                    supplierId: widget.supplierId,
                    pendingStore: widget.repository.pendingStore,
                    coverage: coverage,
                  ),
                ),
              ),
              icon: const Icon(Icons.schedule_outlined),
              label: Text(
                SplyzoLanguageScope.of(context).storeHoursDeliveryTime,
              ),
            ),
          if (widget.canWrite) const SizedBox(height: 10),
          if (widget.canWrite)
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SupplierCheckoutRequestsView(
                    repository: widget.repository,
                    supplierId: widget.supplierId,
                  ),
                ),
              ),
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(context.splyzo.customerDeliveryRequests),
            ),
          const SizedBox(height: 22),
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).deliveryAreas2,
            subtitle: SplyzoLanguageScope.of(context).seeChangeDeliveryFeesArea,
          ),
          const SizedBox(height: 12),
          if (coverage.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).deliveryAreasConfigured,
              message: SplyzoLanguageScope.of(
                context,
              ).chooseActiveAdminApprovedCityPIN,
              icon: Icons.location_off_outlined,
            ),
          ...coverage.map(
            (item) => BuildToCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        color: BuildToPalette.navy,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          item.areaName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      BuildToStatusChip(
                        label: item.active
                            ? SplyzoLanguageScope.of(context).serving
                            : SplyzoLanguageScope.of(context).paused,
                        status: item.active
                            ? BuildToStatus.success
                            : BuildToStatus.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).minimumOrderLine(deliveryMoney(item.minimumPaise)),
                  ),
                  if (item.rates.isEmpty)
                    Text(SplyzoLanguageScope.of(context).deliveryFeeSet)
                  else ...[
                    Text(
                      item.rates.single.quoteRequired
                          ? SplyzoLanguageScope.of(
                              context,
                            ).deliveryFeeNeedsSeparateQuote
                          : SplyzoLanguageScope.of(context).baseDeliveryLine(
                              deliveryMoney(item.rates.single.basePaise),
                            ),
                    ),
                    Text(
                      SplyzoLanguageScope.of(context).handlingLine(
                        deliveryMoney(item.rates.single.handlingPaise),
                      ),
                    ),
                    if (item.rates.single.freeAbovePaise != null)
                      Text(
                        SplyzoLanguageScope.of(context).freeAboveLine(
                          deliveryMoney(item.rates.single.freeAbovePaise!),
                        ),
                      ),
                  ],
                  if (widget.canWrite) ...[
                    const Divider(),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          useSafeArea: true,
                          showDragHandle: true,
                          builder: (sheet) => SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  BuildToSectionHeading(title: item.areaName),
                                  const SizedBox(height: 12),
                                  ListTile(
                                    leading: const Icon(Icons.currency_rupee),
                                    title: Text(
                                      context.splyzo.minimumOrderAmount,
                                    ),
                                    onTap: () {
                                      Navigator.pop(sheet);
                                      unawaited(editMinimum(item));
                                    },
                                  ),
                                  ListTile(
                                    leading: const Icon(Icons.delivery_dining),
                                    title: Text(
                                      SplyzoLanguageScope.of(
                                        context,
                                      ).flatDeliveryFee,
                                    ),
                                    enabled: item.active,
                                    onTap: item.active
                                        ? () {
                                            Navigator.pop(sheet);
                                            unawaited(flatRate(item));
                                          }
                                        : null,
                                  ),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.local_shipping_outlined,
                                    ),
                                    title: Text(
                                      SplyzoLanguageScope.of(
                                        context,
                                      ).truckDeliveryCharges,
                                    ),
                                    enabled: item.active,
                                    onTap: item.active
                                        ? () {
                                            Navigator.pop(sheet);
                                            unawaited(freightRate(item));
                                          }
                                        : null,
                                  ),
                                  const Divider(),
                                  ListTile(
                                    leading: Icon(
                                      item.active
                                          ? Icons.pause_circle_outline
                                          : Icons.play_circle_outline,
                                    ),
                                    title: Text(
                                      item.active
                                          ? SplyzoLanguageScope.of(
                                              context,
                                            ).pauseArea
                                          : SplyzoLanguageScope.of(
                                              context,
                                            ).enableArea2,
                                    ),
                                    onTap: () {
                                      Navigator.pop(sheet);
                                      unawaited(toggle(item));
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(
                          SplyzoLanguageScope.of(context).manageArea,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FreightRateEditor extends StatefulWidget {
  const _FreightRateEditor({
    required this.supplierId,
    required this.areaId,
    required this.repository,
  });
  final String supplierId, areaId;
  final SupplierDeliveryRepository repository;
  @override
  State<_FreightRateEditor> createState() => _FreightRateEditorState();
}

class _FreightRateEditorState extends State<_FreightRateEditor> {
  final fields = {
    for (final key in [
      'vehicle',
      'base',
      'handling',
      'km',
      'tonne',
      'volume',
      'kgCapacity',
      'm3Capacity',
    ])
      key: TextEditingController(
        text: ['vehicle', 'kgCapacity', 'm3Capacity'].contains(key) ? '' : '0',
      ),
  };
  bool saving = false, uncertain = false;
  String? error;
  @override
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving || uncertain) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final vehicle = fields['vehicle']!.text.trim();
      if (vehicle.isEmpty || vehicle.length > 70) throw const FormatException();
      String? capacity(String key) {
        final value = fields[key]!.text.trim();
        if (value.isEmpty) return null;
        catalogQty(value);
        return value;
      }

      await widget.repository.configureFreightRate(
        widget.supplierId,
        widget.areaId,
        {
          'vehicleClass': vehicle,
          'baseFeePaise': deliveryRupeesToPaise(fields['base']!.text),
          'handlingFeePaise': deliveryRupeesToPaise(fields['handling']!.text),
          'perKmPaise': deliveryRupeesToPaise(fields['km']!.text),
          'perTonneKmPaise': deliveryRupeesToPaise(fields['tonne']!.text),
          'perCubicMetreKmPaise': deliveryRupeesToPaise(fields['volume']!.text),
          'weightCapacityKg': capacity('kgCapacity'),
          'volumeCapacityM3': capacity('m3Capacity'),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } on SupplierV21Exception catch (failure) {
      if (mounted) {
        setState(() {
          uncertain = failure.problem == SupplierV21Problem.network;
          error = uncertain
              ? SplyzoLanguageScope.of(
                  context,
                ).savingMayCompletedCloseRefreshDelivery
              : SplyzoLanguageScope.of(
                  context,
                ).tariffWasConfirmedCheckAccessVehicle;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.splyzo.enterVehicleClassExactAmountsAndPositive,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 16,
          ),
          child: ListView(
            children: [
              Text(
                SplyzoLanguageScope.of(context).truckFreightTariff,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).replacesActiveTariffAreaCustomersReceive,
              ),
              for (final entry in {
                'vehicle': SplyzoLanguageScope.of(context).vehicleClass,
                'base': SplyzoLanguageScope.of(context).baseChargePerTrip,
                'handling': SplyzoLanguageScope.of(context).handlingPerTrip,
                'km': SplyzoLanguageScope.of(context).chargePerVehicleKm,
                'tonne': SplyzoLanguageScope.of(context).chargePerTonneKm,
                'volume': SplyzoLanguageScope.of(context).chargePerCubicMeterKm,
                'kgCapacity': SplyzoLanguageScope.of(context).vehicleCapacityKg,
                'm3Capacity':
                    SplyzoLanguageScope.of(context).vehicleCapacityCubicMeter,
              }.entries) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: fields[entry.key],
                  keyboardType: entry.key == 'vehicle'
                      ? TextInputType.text
                      : const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: entry.value),
                ),
              ],
              const SizedBox(height: 16),
              if (error != null)
                Text(error!,
                    style: const TextStyle(color: BuildToPalette.danger)),
              const SizedBox(height: 12),
              BuildToPrimaryButton(
                label: SplyzoLanguageScope.of(context).saveFreightTariff,
                busy: saving,
                onPressed: uncertain ? null : () => unawaited(save()),
              ),
            ],
          ),
        ),
      );
}
