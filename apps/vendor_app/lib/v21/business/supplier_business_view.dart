import 'package:flutter/material.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import '../api/supplier_v21_models.dart';
import '../delivery/supplier_delivery_repository.dart';
import '../delivery/supplier_delivery_view.dart';
import '../rfq/supplier_rfq_repository.dart';
import '../rfq/supplier_rfq_view.dart';
import '../orders/supplier_orders_repository.dart';
import '../care/supplier_care_repository.dart';
import '../care/supplier_care_view.dart';
import '../finance/supplier_finance_repository.dart';
import '../finance/supplier_finance_view.dart';
import '../shipments/supplier_shipments_repository.dart';
import '../design/buildto_theme.dart';
import '../design/buildto_components.dart';

/// Three independent business workspaces sharing a verified supplier identity.
/// Role gates mirror backend permissions; every request is still authorized
/// afresh by the V2.1 server.
class SupplierBusinessView extends StatefulWidget {
  const SupplierBusinessView({
    super.key,
    required this.supplierId,
    required this.role,
    required this.delivery,
    required this.rfqs,
    required this.orders,
    required this.care,
    required this.finance,
    required this.shipments,
    this.onRecheckAccess,
    this.onOpenApplications,
    this.onSignOut,
    this.isVisible = true,
  });

  final String supplierId;
  final SupplierV21Role role;
  final SupplierDeliveryRepository delivery;
  final SupplierRfqRepository rfqs;
  final SupplierOrdersRepository orders;
  final SupplierCareRepository care;
  final SupplierFinanceRepository finance;
  final SupplierShipmentsRepository shipments;
  final VoidCallback? onRecheckAccess, onOpenApplications, onSignOut;
  final bool isVisible;

  @override
  State<SupplierBusinessView> createState() => _SupplierBusinessViewState();
}

class _SupplierBusinessViewState extends State<SupplierBusinessView> {
  int? section;

  @override
  void didUpdateWidget(SupplierBusinessView old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId || old.role != widget.role) {
      section = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManageDelivery = {
      SupplierV21Role.owner,
      SupplierV21Role.manager,
      SupplierV21Role.fulfillment,
    }.contains(widget.role);
    final canQuote = {
      SupplierV21Role.owner,
      SupplierV21Role.manager,
      SupplierV21Role.catalog,
    }.contains(widget.role);
    final canReadFinance = {
      SupplierV21Role.owner,
      SupplierV21Role.manager,
      SupplierV21Role.finance,
    }.contains(widget.role);
    final current = section;
    if (current == null) {
      return ListView(
        key: const Key('supplier-more-menu'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          BuildToSectionHeading(
            title: context.splyzo.profile,
            subtitle: context.splyzo.profileHelp,
          ),
          const SizedBox(height: 16),
          _task(
            context,
            icon: Icons.local_shipping_outlined,
            title: context.splyzo.deliveryAreas,
            subtitle: SplyzoLanguageScope.of(
              context,
            ).whereDeliverChargesOpeningHours,
            onTap: () => setState(() => section = 0),
          ),
          _task(
            context,
            icon: Icons.request_quote_outlined,
            title: context.splyzo.quotes,
            subtitle: context.splyzo.quotesHelp,
            onTap: () => setState(() => section = 1),
          ),
          _task(
            context,
            icon: Icons.assignment_return_outlined,
            title: context.splyzo.returnsReviews,
            subtitle: SplyzoLanguageScope.of(
              context,
            ).returnedMaterialsCustomerFeedback,
            onTap: () => setState(() => section = 2),
          ),
          if (canReadFinance || canManageDelivery)
            _task(
              context,
              icon: Icons.account_balance_wallet_outlined,
              title: context.splyzo.finance,
              subtitle: SplyzoLanguageScope.of(
                context,
              ).paymentsCashCollectionInvoices,
              onTap: () => setState(() => section = 3),
            ),
          if (widget.onOpenApplications != null) ...[
            const SizedBox(height: 12),
            _task(
              context,
              icon: Icons.fact_check_outlined,
              title: SplyzoLanguageScope.of(context).supplierApplications,
              subtitle: SplyzoLanguageScope.of(
                context,
              ).manageBusinessRegistrationDocuments,
              onTap: widget.onOpenApplications!,
            ),
          ],
          if (widget.onSignOut != null)
            _task(
              context,
              icon: Icons.logout,
              title: context.splyzo.signOut,
              subtitle: SplyzoLanguageScope.of(context).signOutAccount,
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: Text(context.splyzo.signOut70d4),
                    content: Text(context.splyzo.unsavedFormsWillBeClosed),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: Text(context.splyzo.staySignedIn),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: Text(context.splyzo.signOut),
                      ),
                    ],
                  ),
                );
                if (mounted && confirmed == true) widget.onSignOut!();
              },
            ),
        ],
      );
    }
    return PopScope(
      canPop: !widget.isVisible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.isVisible) setState(() => section = null);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextButton.icon(
              key: const Key('supplier-more-back'),
              onPressed: () => setState(() => section = null),
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(context.splyzo.backToMore),
            ),
          ),
          Expanded(
            child: current == 0
                ? SupplierDeliveryView(
                    key: ValueKey('delivery-${widget.supplierId}'),
                    supplierId: widget.supplierId,
                    repository: widget.delivery,
                    canWrite: canManageDelivery,
                    onRecheckAccess: widget.onRecheckAccess,
                  )
                : current == 1
                    ? SupplierRfqView(
                        key: ValueKey('rfq-${widget.supplierId}'),
                        supplierId: widget.supplierId,
                        repository: widget.rfqs,
                        canQuote: canQuote,
                        onRecheckAccess: widget.onRecheckAccess,
                      )
                    : current == 2
                        ? SupplierCareView(
                            key: ValueKey('care-${widget.supplierId}'),
                            supplierId: widget.supplierId,
                            repository: widget.care,
                            ordersRepository: widget.orders,
                            canReceive: canManageDelivery,
                            onRecheckAccess: widget.onRecheckAccess,
                          )
                        : SupplierFinanceView(
                            key: ValueKey('finance-${widget.supplierId}'),
                            supplierId: widget.supplierId,
                            finance: widget.finance,
                            orders: widget.orders,
                            shipments: widget.shipments,
                            care: widget.care,
                            canRead: canReadFinance,
                            canIssue: canReadFinance,
                            canRecordCod: canManageDelivery,
                            onRecheckAccess: widget.onRecheckAccess,
                          ),
          ),
        ],
      ),
    );
  }

  Widget _task(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: BuildToCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            onTap: onTap,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 10,
            ),
            leading: CircleAvatar(
              radius: 24,
              backgroundColor: BuildToPalette.sky,
              foregroundColor: BuildToPalette.navy,
              child: Icon(icon),
            ),
            title: Text(title, style: Theme.of(context).textTheme.titleMedium),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.chevron_right_rounded),
          ),
        ),
      );
}
