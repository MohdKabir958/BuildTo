import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_api.dart';
import '../api/supplier_v21_models.dart';
import '../design/buildto_components.dart';
import '../design/buildto_theme.dart';
import 'supplier_dashboard_models.dart';
import 'supplier_dashboard_repository.dart';

enum DashboardDestination { orders, catalog, stock, more }

/// Mounted only for a verified supplier. No persisted business cache:
/// previous figures disappear before refresh and on every failure/scope change.
class SupplierDashboardView extends StatefulWidget {
  const SupplierDashboardView({
    super.key,
    required this.supplierId,
    required this.role,
    required this.repository,
    required this.onNavigate,
    this.onRecheckAccess,
  });
  final String supplierId;
  final SupplierV21Role role;
  final SupplierDashboardRepository repository;
  final ValueChanged<DashboardDestination> onNavigate;
  final VoidCallback? onRecheckAccess;

  @override
  State<SupplierDashboardView> createState() => _SupplierDashboardViewState();
}

class _SupplierDashboardViewState extends State<SupplierDashboardView> {
  SupplierDashboardSnapshot? snapshot;
  String? problem;
  bool loading = true;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void didUpdateWidget(SupplierDashboardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.supplierId != widget.supplierId ||
        oldWidget.role != widget.role ||
        !identical(oldWidget.repository, widget.repository)) {
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _version++;
    super.dispose();
  }

  Future<void> refresh() async {
    final version = ++_version;
    setState(() {
      loading = true;
      snapshot = null;
      problem = null;
    });
    try {
      final data = await widget.repository.load(
        supplierId: widget.supplierId,
        role: widget.role,
      );
      if (!mounted ||
          version != _version ||
          data.supplierId != widget.supplierId) {
        return;
      }
      setState(() {
        snapshot = data;
        loading = false;
      });
    } catch (error) {
      if (!mounted || version != _version) return;
      setState(() {
        snapshot = null;
        loading = false;
        problem = _message(error);
      });
    }
  }

  String _message(Object error) {
    if (error is SupplierV21Exception) {
      return switch (error.problem) {
        SupplierV21Problem.authentication =>
          context.splyzo.yourClerkSessionNeedsVerificationBeforeLoading,
        SupplierV21Problem.forbidden ||
        SupplierV21Problem.notFound =>
          context.splyzo.yourSupplierAccessHasChangedRecheckYour,
        SupplierV21Problem.network ||
        SupplierV21Problem.rateLimited =>
          context.splyzo.couldNotRefreshBusinessDataCheckYour,
        SupplierV21Problem.server =>
          context.splyzo.splyzoDashboardServiceIsTemporarilyUnavailable,
        _ => context.splyzo.unableToVerifySupplierDashboardResponse,
      };
    }
    return context.splyzo.unableToVerifyDashboardNoPreviousFigures;
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return ListView(
        key: const Key('supplier-dashboard-loading'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: const [
          BuildToSkeleton(height: 160),
          SizedBox(height: 18),
          BuildToSkeleton(height: 130),
          SizedBox(height: 12),
          BuildToSkeleton(height: 130),
          SizedBox(height: 16),
          BuildToSkeleton(height: 140),
        ],
      );
    }
    if (problem != null || snapshot == null) {
      return ListView(
        key: const Key('supplier-dashboard-error'),
        padding: const EdgeInsets.fromLTRB(20, 30, 20, 36),
        children: [
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).supplierOverview,
            subtitle: SplyzoLanguageScope.of(
              context,
            ).protectedBusinessFiguresRequireCurrentVerification,
          ),
          const SizedBox(height: 20),
          BuildToStatePanel(
            title: SplyzoLanguageScope.of(context).dashboardUnavailable,
            message: problem ??
                SplyzoLanguageScope.of(context).couldVerifyCurrentSupplierData,
            icon: Icons.shield_outlined,
            actionLabel: SplyzoLanguageScope.of(context).retryDashboard,
            onAction: () => unawaited(refresh()),
          ),
          if (widget.onRecheckAccess != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: widget.onRecheckAccess,
              icon: const Icon(Icons.verified_user_outlined),
              label: Text(
                SplyzoLanguageScope.of(context).recheckSupplierPermissions,
              ),
            ),
          ],
        ],
      );
    }

    final data = snapshot!;
    final metrics = <_OverviewMetric>[
      _OverviewMetric(
        SplyzoLanguageScope.of(context).newOrders2,
        data.awaitingAcceptance,
        Icons.pending_actions_outlined,
        BuildToPalette.orange,
        DashboardDestination.orders,
      ),
      _OverviewMetric(
        SplyzoLanguageScope.of(context).activeOrders,
        data.inFulfillment,
        Icons.local_shipping_outlined,
        BuildToPalette.blue,
        DashboardDestination.orders,
      ),
      _OverviewMetric(
        SplyzoLanguageScope.of(context).products,
        data.publishedListings,
        Icons.inventory_2_outlined,
        BuildToPalette.success,
        DashboardDestination.catalog,
      ),
      _OverviewMetric(
        SplyzoLanguageScope.of(context).warehouses,
        data.activeWarehouses,
        Icons.warehouse_outlined,
        BuildToPalette.navy,
        DashboardDestination.stock,
      ),
    ];
    return RefreshIndicator(
      color: BuildToPalette.navy,
      onRefresh: refresh,
      child: ListView(
        key: const Key('supplier-dashboard-loaded'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  SplyzoLanguageScope.of(context).supplierOverview2,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: context.splyzo.refresh,
                onPressed: () => unawaited(refresh()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _DashboardHero(
            pending: data.awaitingAcceptance,
            onOrders: () => widget.onNavigate(DashboardDestination.orders),
          ),
          const SizedBox(height: 16),
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).businessGlance,
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final columns = width < 260 || scale > 1.5 ? 1 : 2;
              final tileWidth = columns == 1 ? width : (width - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final metric in metrics)
                    SizedBox(
                      width: tileWidth,
                      child: _MetricTile(
                        metric: metric,
                        onTap: () => widget.onNavigate(metric.destination),
                      ),
                    ),
                ],
              );
            },
          ),
          if (data.openInvitations != null) ...[
            const SizedBox(height: 8),
            BuildToCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.request_quote_outlined),
                title: Text(SplyzoLanguageScope.of(context).quotes),
                subtitle: Text(
                  SplyzoLanguageScope.of(context).openMoreViewCustomerRequests,
                ),
                trailing: Text(data.openInvitations!.label),
                onTap: () => widget.onNavigate(DashboardDestination.more),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            SplyzoLanguageScope.of(context).recentRecordsMeansThereMayMore,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 26),
          BuildToSectionHeading(
            title: SplyzoLanguageScope.of(context).recentOrders,
            subtitle: SplyzoLanguageScope.of(context).lastFiveOrders,
          ),
          const SizedBox(height: 12),
          if (data.recentOrders.isEmpty)
            BuildToStatePanel(
              title: SplyzoLanguageScope.of(context).ordersYet,
              message: SplyzoLanguageScope.of(
                context,
              ).newCustomerOrdersAppearHere,
              icon: Icons.receipt_long_outlined,
            )
          else
            BuildToCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < data.recentOrders.length; i++) ...[
                    _OrderPreview(order: data.recentOrders[i]),
                    if (i < data.recentOrders.length - 1)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => widget.onNavigate(DashboardDestination.orders),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(SplyzoLanguageScope.of(context).viewOrders),
          ),
        ],
      ),
    );
  }
}

class _OverviewMetric {
  const _OverviewMetric(
    this.label,
    this.count,
    this.icon,
    this.accent,
    this.destination,
  );
  final String label;
  final DashboardCount count;
  final IconData icon;
  final Color accent;
  final DashboardDestination destination;
}

class _DashboardHero extends StatelessWidget {
  const _DashboardHero({required this.pending, required this.onOrders});
  final DashboardCount pending;
  final VoidCallback onOrders;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: BuildToPalette.navy,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const Icon(Icons.receipt_long_outlined, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                SplyzoLanguageScope.of(context).ordersReviewLine(pending.label),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: onOrders,
                child: Text(
                  SplyzoLanguageScope.of(context).reviewOrders,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      );
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric, required this.onTap});
  final _OverviewMetric metric;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => BuildToCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(metric.icon, color: metric.accent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        metric.count.label,
                        key: Key('dashboard-metric-${metric.label}'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: 16),
                  ],
                ),
                const SizedBox(height: 8),
                Text(metric.label,
                    style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      );
}

class _OrderPreview extends StatelessWidget {
  const _OrderPreview({required this.order});
  final DashboardOrder order;

  BuildToStatus get status => switch (order.status) {
        DashboardOrderStatus.pendingAcceptance => BuildToStatus.warning,
        DashboardOrderStatus.confirmed ||
        DashboardOrderStatus.packing ||
        DashboardOrderStatus.ready =>
          BuildToStatus.pending,
        DashboardOrderStatus.dispatched ||
        DashboardOrderStatus.partiallyDelivered =>
          BuildToStatus.warning,
        DashboardOrderStatus.delivered => BuildToStatus.success,
        DashboardOrderStatus.cancelled ||
        DashboardOrderStatus.rejected =>
          BuildToStatus.danger,
      };

  @override
  Widget build(BuildContext context) {
    final localDate = order.createdAt.toLocal();
    final date = '${localDate.day.toString().padLeft(2, '0')}/'
        '${localDate.month.toString().padLeft(2, '0')}/'
        '${localDate.year}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                color: BuildToPalette.navy,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  SplyzoLanguageScope.of(context).orderLine3(order.shortId),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(date, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              BuildToStatusChip(
                label: SplyzoLanguageScope.of(
                  context,
                ).dashboardOrderStatusLabel(order.status.name),
                status: status,
              ),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).materialLineSLine(order.lineCount),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
