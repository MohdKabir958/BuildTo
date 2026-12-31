import 'dart:async';
import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../design/buildto_components.dart';
import '../language/supplier_language_saver.dart';
import '../design/buildto_theme.dart';
import '../api/supplier_v21_models.dart';
import '../dashboard/supplier_dashboard_repository.dart';
import '../dashboard/supplier_dashboard_view.dart';
import '../catalog/supplier_catalog_repository.dart';
import '../catalog/supplier_catalog_view.dart';
import '../inventory/supplier_inventory_repository.dart';
import '../inventory/supplier_inventory_view.dart';
import '../delivery/supplier_delivery_repository.dart';
import '../delivery/supplier_delivery_view.dart';
import '../business/supplier_business_view.dart';
import '../rfq/supplier_rfq_repository.dart';
import '../orders/supplier_orders_repository.dart';
import '../orders/supplier_orders_view.dart';
import '../shipments/supplier_shipments_repository.dart';
import '../shipments/supplier_shipments_view.dart';
import '../care/supplier_care_repository.dart';
import '../finance/supplier_finance_repository.dart';
import '../notifications/supplier_notifications.dart';
import '../delivery/supplier_checkout_requests_view.dart';

/// Supplier shell. It does not activate the legacy restaurant APIs or
/// represent unauthenticated fixture values as live supplier data.
/// Access is gated by verified Clerk + V2.1 membership.
class BuildToSupplierPreviewApp extends StatelessWidget {
  const BuildToSupplierPreviewApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: SplyzoLanguageScope.of(context).splyzoSupplier,
        debugShowCheckedModeBanner: false,
        theme: SplyzoTheme.light(),
        home: const BuildToSupplierShell(),
      );
}

enum BuildToSupplierTab { home, orders, catalog, stock, more }

class BuildToSupplierShell extends StatefulWidget {
  const BuildToSupplierShell({
    super.key,
    this.verifiedSupplier,
    this.dashboardRepository,
    this.catalogRepository,
    this.inventoryRepository,
    this.deliveryRepository,
    this.rfqRepository,
    this.ordersRepository,
    this.shipmentsRepository,
    this.careRepository,
    this.financeRepository,
    this.notificationsRepository,
    this.displayName,
    this.onSwitchSupplier,
    this.onSignOut,
    this.onRefresh,
    this.onOpenApplications,
    this.canSwitchSupplier = false,
  });

  final SupplierV21Membership? verifiedSupplier;
  final SupplierDashboardRepository? dashboardRepository;
  final SupplierCatalogRepository? catalogRepository;
  final SupplierInventoryRepository? inventoryRepository;
  final SupplierDeliveryRepository? deliveryRepository;
  final SupplierRfqRepository? rfqRepository;
  final SupplierOrdersRepository? ordersRepository;
  final SupplierShipmentsRepository? shipmentsRepository;
  final SupplierCareRepository? careRepository;
  final SupplierFinanceRepository? financeRepository;
  final SupplierNotificationsRepository? notificationsRepository;
  final String? displayName;
  final VoidCallback? onSwitchSupplier,
      onSignOut,
      onRefresh,
      onOpenApplications;
  final bool canSwitchSupplier;

  @override
  State<BuildToSupplierShell> createState() => _BuildToSupplierShellState();
}

class _BuildToSupplierShellState extends State<BuildToSupplierShell> {
  BuildToSupplierTab selected = BuildToSupplierTab.home;
  SplyzoLanguage? _localLanguage;
  SplyzoLanguage? _savedLocalLanguage;
  String? _highlightOrderId;
  int _languageGeneration = 0;
  final _bellKey = GlobalKey<SupplierNotificationBellState>();

  Future<void> _openNotifications() async {
    final repo = widget.notificationsRepository;
    if (repo == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SupplierNotificationsView(
          repository: repo,
          onUnreadChanged: (count) => _bellKey.currentState?.setUnread(count),
          onOpenTarget: (target, id) {
            if (!mounted) return;
            if (target == SupplierDeepLinkTarget.orders) {
              setState(() {
                selected = BuildToSupplierTab.orders;
                _highlightOrderId = id;
              });
            } else if (target == SupplierDeepLinkTarget.applications) {
              widget.onOpenApplications?.call();
            } else if (target == SupplierDeepLinkTarget.checkoutRequests &&
                widget.deliveryRepository != null &&
                widget.verifiedSupplier != null) {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SupplierCheckoutRequestsView(
                    repository: widget.deliveryRepository!,
                    supplierId: widget.verifiedSupplier!.supplierId,
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
    _bellKey.currentState?.poll();
  }

  Future<void> _chooseLanguage(SplyzoLanguage language) async {
    final strings = SplyzoStrings(language);
    final picked = await showModalBottomSheet<SplyzoLanguage>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.chooseLanguage,
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              for (final option in SplyzoLanguage.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                    ),
                    onPressed: () => Navigator.pop(sheet, option),
                    icon: Icon(
                      option == language
                          ? Icons.check_circle_rounded
                          : Icons.language_rounded,
                    ),
                    label: Text(
                      option.label,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final onChanged = SplyzoLanguageScope.onLanguageChangedOf(context);
    if (onChanged != null) {
      onChanged(picked);
      return;
    }
    // Standalone shell (no app scope): persist through the same shared
    // serialized saver and revert-on-failure rule as the auth gate,
    // never local-only. Last pick wins; failures stay visible.
    final generation = ++_languageGeneration;
    setState(() => _localLanguage = picked);
    try {
      await supplierLanguageSaver.save(picked);
      _savedLocalLanguage = picked;
    } catch (_) {
      if (!mounted || generation != _languageGeneration) return;
      setState(() => _localLanguage = _savedLocalLanguage);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(SplyzoStrings(picked).languageSaveFailed)),
      );
    }
  }

  Future<void> _openShipments(SupplierOrder order) async {
    final member = widget.verifiedSupplier;
    if (member == null ||
        widget.shipmentsRepository == null ||
        widget.inventoryRepository == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .96,
        child: SupplierShipmentsView(
          key: ValueKey('${member.supplierId}-${order.id}'),
          supplierId: member.supplierId,
          order: order,
          repository: widget.shipmentsRepository!,
          inventory: widget.inventoryRepository!,
          canFulfill: const {
            SupplierV21Role.owner,
            SupplierV21Role.manager,
            SupplierV21Role.fulfillment,
          }.contains(member.role),
          onRecheckAccess: widget.onRefresh,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 350;
    // Products tab carries its own search/tabs chrome; the shell
    // header collapses to one row there so the grid gets the screen.
    final compact = selected == BuildToSupplierTab.catalog;
    final language = SplyzoLanguageScope.maybeOf(context)?.language ??
        _localLanguage ??
        SplyzoLanguage.english;
    final strings = SplyzoStrings(language);
    final content = Scaffold(
      body: SafeArea(
        child: BuildToPageWidth(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  narrow ? 8 : 12,
                  compact ? 2 : 8,
                  narrow ? 4 : 8,
                  compact ? 2 : 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Image.asset(
                                'assets/images/splyzo_appbar_logo.webp',
                                key: const Key('splyzo-supplier-appbar-logo'),
                                height: compact ? 30 : 42,
                                fit: BoxFit.contain,
                                alignment: Alignment.centerLeft,
                                filterQuality: FilterQuality.high,
                                semanticLabel: 'Splyzo',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: BuildToStatusChip(
                            label: widget.verifiedSupplier == null
                                ? SplyzoLanguageScope.of(context).staging
                                : strings.verified,
                            status: widget.verifiedSupplier == null
                                ? BuildToStatus.pending
                                : BuildToStatus.success,
                          ),
                        ),
                        if (widget.verifiedSupplier != null &&
                            widget.notificationsRepository != null)
                          SupplierNotificationBell(
                            key: _bellKey,
                            repository: widget.notificationsRepository!,
                            onPressed: () => unawaited(_openNotifications()),
                          ),
                        if (widget.verifiedSupplier != null)
                          PopupMenuButton<String>(
                            tooltip: context.splyzo.accountActions,
                            onSelected: (value) {
                              if (value == 'language') {
                                _chooseLanguage(language);
                              }
                              if (value == 'refresh') {
                                widget.onRefresh?.call();
                              }
                              if (value == 'switch') {
                                widget.onSwitchSupplier?.call();
                              }
                              if (value == 'signout') {
                                widget.onSignOut?.call();
                              }
                              if (value == 'applications') {
                                widget.onOpenApplications?.call();
                              }
                            },
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 'language',
                                child: Text(
                                  '${strings.languageLabel}: ${language.label}',
                                ),
                              ),
                              if (widget.onRefresh != null)
                                PopupMenuItem(
                                  value: 'refresh',
                                  child: Text(strings.refresh),
                                ),
                              if (widget.canSwitchSupplier &&
                                  widget.onSwitchSupplier != null)
                                PopupMenuItem(
                                  value: 'switch',
                                  child: Text(
                                    SplyzoLanguageScope.of(
                                      context,
                                    ).switchSupplier,
                                  ),
                                ),
                              if (widget.onOpenApplications != null)
                                PopupMenuItem(
                                  value: 'applications',
                                  child: Text(strings.applications),
                                ),
                              if (widget.onSignOut != null)
                                PopupMenuItem(
                                  value: 'signout',
                                  child: Text(strings.signOut),
                                ),
                            ],
                            icon: const Icon(Icons.more_vert_rounded),
                          ),
                      ],
                    ),
                    if (widget.verifiedSupplier != null && !compact) ...[
                      const SizedBox(height: 4),
                      Text(
                        widget.displayName ??
                            SplyzoLanguageScope.of(context).supplierWorkspace,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        SplyzoLanguageScope.of(context).supplierLine(
                          SplyzoLanguageScope.of(
                            context,
                          ).roleNameLabel(widget.verifiedSupplier!.role.name),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: selected.index,
                  children: [
                    if (widget.verifiedSupplier != null &&
                        widget.dashboardRepository != null)
                      SupplierDashboardView(
                        supplierId: widget.verifiedSupplier!.supplierId,
                        role: widget.verifiedSupplier!.role,
                        repository: widget.dashboardRepository!,
                        onRecheckAccess: widget.onRefresh,
                        onNavigate: (destination) => setState(() {
                          selected = switch (destination) {
                            DashboardDestination.orders =>
                              BuildToSupplierTab.orders,
                            DashboardDestination.catalog =>
                              BuildToSupplierTab.catalog,
                            DashboardDestination.stock =>
                              BuildToSupplierTab.stock,
                            DashboardDestination.more =>
                              BuildToSupplierTab.more,
                          };
                        }),
                      )
                    else
                      _HomeTab(verifiedSupplier: widget.verifiedSupplier),
                    if (widget.verifiedSupplier != null &&
                        widget.ordersRepository != null)
                      SupplierOrdersView(
                        key: ValueKey(
                          'orders-${widget.verifiedSupplier!.supplierId}-${_highlightOrderId ?? ''}',
                        ),
                        highlightOrderId: _highlightOrderId,
                        supplierId: widget.verifiedSupplier!.supplierId,
                        repository: widget.ordersRepository!,
                        canFulfill: const {
                          SupplierV21Role.owner,
                          SupplierV21Role.manager,
                          SupplierV21Role.fulfillment,
                        }.contains(widget.verifiedSupplier!.role),
                        onRecheckAccess: widget.onRefresh,
                        onOpenShipments: (order) =>
                            unawaited(_openShipments(order)),
                      )
                    else
                      _RestrictedTab(
                        verifiedSupplier: widget.verifiedSupplier,
                        title: strings.orders,
                        subtitle: strings.ordersHelp,
                        icon: Icons.receipt_long_outlined,
                      ),
                    if (widget.verifiedSupplier != null &&
                        widget.catalogRepository != null)
                      SupplierCatalogView(
                        key: ValueKey(
                          'catalog-${widget.verifiedSupplier!.supplierId}',
                        ),
                        supplierId: widget.verifiedSupplier!.supplierId,
                        repository: widget.catalogRepository!,
                        canWrite: const {
                          SupplierV21Role.owner,
                          SupplierV21Role.manager,
                          SupplierV21Role.catalog,
                        }.contains(widget.verifiedSupplier!.role),
                        onRecheckAccess: widget.onRefresh,
                        // Stock and delivery keep their existing screens;
                        // My products only links to them.
                        onOpenStock: () => setState(
                          () => selected = BuildToSupplierTab.stock,
                        ),
                        onOpenDelivery: widget.deliveryRepository == null
                            ? () => setState(
                                  () => selected = BuildToSupplierTab.more,
                                )
                            : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => Scaffold(
                                      body: SafeArea(
                                        child: SupplierDeliveryView(
                                          supplierId: widget
                                              .verifiedSupplier!.supplierId,
                                          repository:
                                              widget.deliveryRepository!,
                                          canWrite: const {
                                            SupplierV21Role.owner,
                                            SupplierV21Role.manager,
                                            SupplierV21Role.fulfillment,
                                          }.contains(
                                            widget.verifiedSupplier!.role,
                                          ),
                                          onRecheckAccess: widget.onRefresh,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                      )
                    else
                      _RestrictedTab(
                        verifiedSupplier: widget.verifiedSupplier,
                        title: strings.products,
                        subtitle: strings.productsHelp,
                        icon: Icons.category_outlined,
                      ),
                    if (widget.verifiedSupplier != null &&
                        widget.inventoryRepository != null &&
                        widget.catalogRepository != null)
                      SupplierInventoryView(
                        key: ValueKey(
                          'stock-${widget.verifiedSupplier!.supplierId}',
                        ),
                        supplierId: widget.verifiedSupplier!.supplierId,
                        repository: widget.inventoryRepository!,
                        catalog: widget.catalogRepository!,
                        canWrite: const {
                          SupplierV21Role.owner,
                          SupplierV21Role.manager,
                          SupplierV21Role.inventory,
                        }.contains(widget.verifiedSupplier!.role),
                        onRecheckAccess: widget.onRefresh,
                      )
                    else
                      _RestrictedTab(
                        verifiedSupplier: widget.verifiedSupplier,
                        title: SplyzoLanguageScope.of(context).warehouseStock,
                        subtitle: SplyzoLanguageScope.of(
                          context,
                        ).seeWarehouseBalancesMovementsControlledStock,
                        icon: Icons.warehouse_outlined,
                      ),
                    if (widget.verifiedSupplier != null &&
                        widget.deliveryRepository != null &&
                        widget.rfqRepository != null &&
                        widget.ordersRepository != null &&
                        widget.careRepository != null &&
                        widget.financeRepository != null &&
                        widget.shipmentsRepository != null)
                      SupplierBusinessView(
                        key: ValueKey(
                          'more-${widget.verifiedSupplier!.supplierId}',
                        ),
                        supplierId: widget.verifiedSupplier!.supplierId,
                        role: widget.verifiedSupplier!.role,
                        delivery: widget.deliveryRepository!,
                        rfqs: widget.rfqRepository!,
                        orders: widget.ordersRepository!,
                        care: widget.careRepository!,
                        finance: widget.financeRepository!,
                        shipments: widget.shipmentsRepository!,
                        onRecheckAccess: widget.onRefresh,
                        onOpenApplications: widget.onOpenApplications,
                        onSignOut: widget.onSignOut,
                        isVisible: selected == BuildToSupplierTab.more,
                      )
                    else
                      _RestrictedTab(
                        verifiedSupplier: widget.verifiedSupplier,
                        onOpenApplications: widget.onOpenApplications,
                        title: strings.profile,
                        subtitle: strings.profileHelp,
                        icon: Icons.business_center_outlined,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected.index,
        onDestinationSelected: (index) => setState(() {
          selected = BuildToSupplierTab.values[index];
        }),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: strings.home,
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long_rounded),
            label: strings.orders,
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view_rounded),
            label: strings.products,
          ),
          NavigationDestination(
            icon: const Icon(Icons.warehouse_outlined),
            selectedIcon: const Icon(Icons.warehouse_rounded),
            label: strings.stock,
          ),
          NavigationDestination(
            icon: const Icon(Icons.menu_rounded),
            selectedIcon: const Icon(Icons.menu_open_rounded),
            label: strings.more,
          ),
        ],
      ),
    );
    // One app-level scope (auth gate). Local scope only for standalone tests.
    if (SplyzoLanguageScope.maybeOf(context) != null) return content;
    return SplyzoLanguageScope(
      language: language,
      onLanguageChanged: (picked) => setState(() => _localLanguage = picked),
      child: content,
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({this.verifiedSupplier});
  final SupplierV21Membership? verifiedSupplier;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          Text(
            SplyzoLanguageScope.of(context).supplierWorkspace2,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            SplyzoLanguageScope.of(context)
                .constructionMaterialsManagedConfidence,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [
                  BuildToPalette.navyDeep,
                  BuildToPalette.navy,
                  SplyzoColors.primaryText,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
            ),
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_outlined,
                      color: BuildToPalette.white,
                      size: 21,
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        SplyzoLanguageScope.of(context).splyzoSUPPLIER,
                        style: const TextStyle(
                          color: BuildToPalette.white,
                          letterSpacing: 1.4,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  SplyzoLanguageScope.of(context).betterWayRunMaterialBusiness,
                  style: const TextStyle(
                    color: BuildToPalette.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                    height: 1.16,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  SplyzoLanguageScope.of(
                    context,
                  ).listingsInventoryOrdersFulfillment,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 12, height: 1.5),
                ),
                const SizedBox(height: 20),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: BuildToPalette.white.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(50),
                    border: Border.all(
                      color: BuildToPalette.white.withValues(alpha: .28),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: BuildToPalette.white,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          verifiedSupplier == null
                              ? SplyzoLanguageScope.of(
                                  context,
                                ).secureAccountAccessComingS02
                              : SplyzoLanguageScope.of(
                                  context,
                                ).supplierIdentityVerifiedSplyzo,
                          style: const TextStyle(
                            color: BuildToPalette.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          BuildToSectionHeading(
            title: context.splyzo.manageBusiness,
            subtitle: context.splyzo.manageBusinessHelp,
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth < 360 ? 1 : 2;
              return GridView.count(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: columns == 1 ? 2.35 : 1.33,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _ActionTile(
                    icon: Icons.receipt_long_rounded,
                    title: context.splyzo.orders,
                    subtitle: context.splyzo.fulfillmentQueue,
                    accent: BuildToPalette.orange,
                  ),
                  _ActionTile(
                    icon: Icons.inventory_2_outlined,
                    title: context.splyzo.products,
                    subtitle: context.splyzo.productsPricing,
                    accent: BuildToPalette.blue,
                  ),
                  _ActionTile(
                    icon: Icons.warehouse_outlined,
                    title: context.splyzo.stock,
                    subtitle: context.splyzo.warehousesStock,
                    accent: BuildToPalette.success,
                  ),
                  _ActionTile(
                    icon: Icons.request_quote_outlined,
                    title: context.splyzo.quotes,
                    subtitle: context.splyzo.quotesRequests,
                    accent: BuildToPalette.navy,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 22),
          BuildToStatePanel(
            icon: verifiedSupplier == null
                ? Icons.shield_outlined
                : Icons.verified_user_outlined,
            title: verifiedSupplier == null
                ? SplyzoLanguageScope.of(context).accountConnectionRequired
                : SplyzoLanguageScope.of(context).supplierAccessVerified,
            message: verifiedSupplier == null
                ? SplyzoLanguageScope.of(context)
                    .s01DesignFoundationClerkSignLive
                : SplyzoLanguageScope.of(
                    context,
                  ).activeSupplierMembershipWasCheckedSplyzo,
          ),
        ],
      );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) => BuildToCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: accent, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
}

class _RestrictedTab extends StatelessWidget {
  const _RestrictedTab({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.verifiedSupplier,
    this.onOpenApplications,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final SupplierV21Membership? verifiedSupplier;
  final VoidCallback? onOpenApplications;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 30, 20, 30),
        children: [
          BuildToSectionHeading(title: title, subtitle: subtitle),
          const SizedBox(height: 22),
          if (onOpenApplications != null && verifiedSupplier != null) ...[
            BuildToPrimaryButton(
              label: SplyzoLanguageScope.of(context).supplierApplications,
              icon: Icons.fact_check_outlined,
              onPressed: onOpenApplications,
            ),
            const SizedBox(height: 16),
          ],
          BuildToStatePanel(
            title: verifiedSupplier == null
                ? SplyzoLanguageScope.of(context).secureWorkspace
                : SplyzoLanguageScope.of(context).supplierAccessVerified,
            message: verifiedSupplier == null
                ? SplyzoLanguageScope.of(
                    context,
                  ).signApprovedSupplierAccountViewReal
                : SplyzoLanguageScope.of(
                    context,
                  ).activeBackendVerifiedMembershipFeatureConnectLine(
                    SplyzoLanguageScope.of(
                      context,
                    ).roleNameLabel(verifiedSupplier!.role.name),
                  ),
            icon: icon,
          ),
        ],
      );
}
