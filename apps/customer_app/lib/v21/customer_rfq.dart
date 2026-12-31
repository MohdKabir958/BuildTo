import 'package:flutter/material.dart';
import 'customer_api.dart';
import 'customer_design.dart';
import 'customer_catalog.dart';
import 'customer_checkout.dart';
import 'customer_orders.dart';
import 'package:splyzo_ui/splyzo_ui.dart';

class RfqsPage extends StatefulWidget {
  const RfqsPage({super.key});
  @override
  State<RfqsPage> createState() => _RfqsPageState();
}

class _RfqsPageState extends State<RfqsPage> {
  int _generation = 0;
  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).bulkQuotations),
      ),
      body: SignedIn(
        child: CustomerPagedList(
          key: ValueKey(_generation),
          loadPage: (cursor) => s.api.pageOf('/api/v2/rfqs', cursor: cursor),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                SplyzoLanguageScope.of(context).bigPlansBetterSourcing,
                style: Theme.of(c).textTheme.headlineLarge,
              ),
              const SizedBox(height: 12),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).compareMaterialPricesFreightDeliveryTerms,
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 22),
              ActionButton(
                SplyzoLanguageScope.of(context).requestQuotation,
                () async {
                  await Navigator.push(
                    c,
                    MaterialPageRoute(builder: (_) => const NewRfqPage()),
                  );
                  if (mounted) setState(() => _generation++);
                },
                icon: Icons.add,
              ),
              Section(SplyzoLanguageScope.of(context).requests),
            ],
          ),
          empty: EmptyState(
            SplyzoLanguageScope.of(context).nextProjectStartsHere,
            SplyzoLanguageScope.of(c).createMaterialRequestInviteSuppliers,
          ),
          itemBuilder: (r) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              padding: 6,
              child: ListTile(
                title: Text(field(r, 'publicNumber')),
                subtitle: Text(
                  SplyzoLanguageScope.of(context).materialsLine(
                    rows(r['items']).length,
                    SplyzoLanguageScope.of(c).statusLabel('${r['status']}'),
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => push(c, RfqDetailPage(field(r, 'id'))),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NewRfqPage extends StatefulWidget {
  const NewRfqPage({super.key, this.product});
  final Data? product;
  @override
  State<NewRfqPage> createState() => _NewRfqPageState();
}

class _NewRfqPageState extends State<NewRfqPage> {
  final lines = <Data>[];
  final suppliers = <String, String>{};
  final invited = <String>{};
  final notes = TextEditingController();
  final key = requestKey();
  String? addressId, createdId;
  Data? submitted;
  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  Future<void> addMaterial(Data product) async {
    final api = CustomerScope.of(context).api;
    final offers = await api.offers(field(product, 'id'));
    if (!mounted) return;
    if (offers.isEmpty) {
      throw const CustomerProblem.of(
        CustomerProblemKind.noSupplierOffersAreAvailableToInvite,
      );
    }
    final unit = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(SplyzoLanguageScope.of(context).chooseSellingUnit),
        children: offers
            .map((o) => field(o, 'unitCode'))
            .toSet()
            .map(
              (u) => SimpleDialogOption(
                onPressed: () => Navigator.pop(c, u),
                child: Text(u),
              ),
            )
            .toList(),
      ),
    );
    if (unit == null || !mounted) return;
    final quantity = await ask(
      context,
      SplyzoLanguageScope.of(context).requiredQuantity,
      SplyzoLanguageScope.of(context).quantityInUnitLine(unit),
      initial: field(
        offers.firstWhere((o) => o['unitCode'] == unit),
        'minOrderQty',
        '1',
      ),
      numeric: true,
    );
    if (quantity == null) return;
    if (scaled(quantity, 3) <= BigInt.zero) {
      throw const CustomerProblem.of(
        CustomerProblemKind.quantityMustBePositive,
      );
    }
    setState(() {
      lines.add({
        'productId': product['id'],
        'description': product['name'],
        'quantity': quantity,
        'unitCode': unit,
      });
      for (final o in offers.where((o) => o['unitCode'] == unit)) {
        suppliers[field(o, 'supplierId')] = field(
          o,
          'supplierName',
          SplyzoLanguageScope.of(context).approvedSupplier,
        );
      }
    });
  }

  @override
  Widget build(BuildContext c) {
    final s = CustomerScope.of(c);
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).requestQuotation),
      ),
      body: SignedIn(
        child: RemotePage<List<Data>>(
          load: s.api.addresses,
          builder: (addresses, reload) => ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Text(
                SplyzoLanguageScope.of(context).tellWhatReBuilding,
                style: Theme.of(c).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                SplyzoLanguageScope.of(
                  context,
                ).chooseMaterialsDeliverySiteInviteSuppliers,
                style: const TextStyle(color: muted),
              ),
              AbsorbPointer(
                absorbing: submitted != null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Section(SplyzoLanguageScope.of(context).materials),
                    ...lines.asMap().entries.map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Panel(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${e.value['description']}\n${e.value['quantity']} ${e.value['unitCode']}',
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: SplyzoLanguageScope.of(
                                      context,
                                    ).removeMaterial,
                                    onPressed: () =>
                                        setState(() => lines.removeAt(e.key)),
                                    icon: const Icon(Icons.close),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    if (lines.length < 30)
                      ActionButton(
                        SplyzoLanguageScope.of(context).addMaterial,
                        () async {
                          final p = widget.product != null && lines.isEmpty
                              ? widget.product
                              : await Navigator.push<Data>(
                                  c,
                                  MaterialPageRoute(
                                    builder: (_) => const MaterialPicker(),
                                  ),
                                );
                          if (p != null) await addMaterial(p);
                        },
                        icon: Icons.add,
                        tonal: true,
                      ),
                    Section(SplyzoLanguageScope.of(context).deliverySite),
                    DropdownButtonFormField<String>(
                      initialValue: addressId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        label: RequiredLabel(
                            SplyzoLanguageScope.of(c).savedDeliveryAddress),
                      ),
                      items: addresses
                          .map(
                            (a) => DropdownMenuItem(
                              value: field(a, 'id'),
                              child: Text(
                                '${a['label']} · ${a['postalCode']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => addressId = v),
                    ),
                    if (addresses.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          SplyzoLanguageScope.of(
                            context,
                          ).addDeliveryAddressProfileFirst,
                        ),
                      ),
                    Section(
                      SplyzoLanguageScope.of(context).inviteSuppliers,
                    ),
                    if (suppliers.isEmpty)
                      Text(
                        SplyzoLanguageScope.of(
                          context,
                        ).supplierChoicesAppearAddingMaterial,
                        style: const TextStyle(color: muted),
                      ),
                    ...suppliers.entries.map(
                      (e) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.value),
                        subtitle: Text(
                          SplyzoLanguageScope.of(context).referenceLine2(
                            e.key.length > 8 ? e.key.substring(0, 8) : e.key,
                          ),
                          style: const TextStyle(fontSize: 11),
                        ),
                        value: invited.contains(e.key),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            invited.add(e.key);
                          } else {
                            invited.remove(e.key);
                          }
                        }),
                      ),
                    ),
                    const SizedBox(height: 15),
                    TextField(
                      controller: notes,
                      maxLength: 1000,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: SplyzoLanguageScope.of(
                          context,
                        ).materialDeliveryNotesOptional,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ActionButton(
                submitted == null
                    ? SplyzoLanguageScope.of(context).sendSuppliers
                    : SplyzoLanguageScope.of(context).finishSendingRequest,
                () async {
                  if (submitted == null) {
                    if (lines.isEmpty || addressId == null || invited.isEmpty) {
                      throw const CustomerProblem.of(
                        CustomerProblemKind
                            .addMaterialsSelectAddressAndInviteSuppliers,
                      );
                    }
                    final a = addresses.firstWhere((a) => a['id'] == addressId);
                    setState(
                      () => submitted = {
                        'siteSnapshot': {
                          'city': a['cityName'],
                          'postalCode': a['postalCode'],
                          'siteNotes':
                              '${a['line1']}, ${a['locality']}'.substring(
                            0,
                            ('${a['line1']}, ${a['locality']}')
                                .length
                                .clamp(0, 300),
                          ),
                        },
                        'items': lines
                            .map((l) => Map<String, dynamic>.from(l))
                            .toList(),
                        if (notes.text.trim().isNotEmpty)
                          'notes': notes.text.trim(),
                      },
                    );
                  }
                  if (createdId == null) {
                    final r = object(
                      await s.api.call(
                        '/api/v2/rfqs',
                        method: 'POST',
                        key: key,
                        body: submitted,
                      ),
                    );
                    createdId = field(r, 'id');
                  }
                  final current = object(
                    await s.api.call('/api/v2/rfqs/$createdId'),
                  );
                  if (current['status'] == 'DRAFT') {
                    await s.api.call(
                      '/api/v2/rfqs/$createdId/open',
                      method: 'POST',
                      body: {},
                    );
                  }
                  for (final supplier in invited) {
                    await s.api.call(
                      '/api/v2/rfqs/$createdId/invitations/$supplier',
                      method: 'POST',
                      body: {},
                    );
                  }
                  if (c.mounted) {
                    Navigator.of(c).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => RfqDetailPage(createdId!),
                      ),
                    );
                  }
                },
                icon: Icons.send_outlined,
              ),
              if (submitted != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    SplyzoLanguageScope.of(
                      context,
                    ).requestRetainedSafeRetryConnectionInterruption,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ),
              const SizedBox(height: 25),
            ],
          ),
        ),
      ),
    );
  }
}

class MaterialPicker extends StatefulWidget {
  const MaterialPicker({super.key});
  @override
  State<MaterialPicker> createState() => _MaterialPickerState();
}

class _MaterialPickerState extends State<MaterialPicker> {
  String search = '';
  String? cursor;
  final _seenCursors = <String>{};
  final text = TextEditingController();
  final items = <Data>[];
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return Scaffold(
      appBar: AppBar(
        title: Text(SplyzoLanguageScope.of(context).chooseMaterial),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: TextField(
              controller: text,
              onSubmitted: (v) => setState(() {
                search = v.trim();
                cursor = null;
                items.clear();
                _seenCursors.clear();
              }),
              decoration: InputDecoration(
                labelText: SplyzoLanguageScope.of(context).searchMaterials2,
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: RemotePage<CustomerPage>(
              key: ValueKey(search),
              load: () async {
                final requested = cursor;
                if (requested == null) {
                  _seenCursors.clear();
                } else {
                  _seenCursors.add(requested);
                }
                final result = await api.products(
                  search: search,
                  cursor: requested,
                );
                for (final item in result.items) {
                  if (!items.any((x) => x['id'] == item['id'])) items.add(item);
                }
                return result;
              },
              builder: (page, reload) => ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  ...items.map(
                    (p) => ListTile(
                      leading: Icon(
                        materialIcon(field(p, 'name')),
                        color: accent,
                      ),
                      title: Text(field(p, 'name')),
                      subtitle: Text(field(object(p['category']), 'name')),
                      trailing: const Icon(Icons.add_circle_outline),
                      onTap: () => Navigator.pop(c, p),
                    ),
                  ),
                  if (items.isEmpty && !page.capped)
                    EmptyState(
                      SplyzoLanguageScope.of(context).materialsFound,
                      SplyzoLanguageScope.of(c).tryDifferentSearch,
                    ),
                  MoreItemsDisclosure(
                    show: page.capped ||
                        (page.nextCursor != null &&
                            (page.nextCursor == cursor ||
                                _seenCursors.contains(page.nextCursor))),
                  ),
                  if (page.nextCursor != null &&
                      page.nextCursor != cursor &&
                      !_seenCursors.contains(page.nextCursor))
                    OutlinedButton(
                      onPressed: () {
                        cursor = page.nextCursor;
                        reload();
                      },
                      child: Text(
                        SplyzoLanguageScope.of(context).loadMore,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RfqDetailPage extends StatelessWidget {
  const RfqDetailPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext c) {
    final api = CustomerScope.of(c).api;
    return RemotePage<Data>(
      title: SplyzoLanguageScope.of(c).quotationRequest,
      load: () async => {
        'rfq': await api.call('/api/v2/rfqs/$id'),
        'quotes': await api.allPages('/api/v2/rfqs/$id/quotes'),
      },
      builder: (data, reload) {
        final rfq = object(data['rfq']);
        final quotes = rows(data['quotes']);
        quotes.sort(
          (a, b) => (BigInt.tryParse(field(a, 'totalPaise')) ?? BigInt.zero)
              .compareTo(
            BigInt.tryParse(field(b, 'totalPaise')) ?? BigInt.zero,
          ),
        );
        return ListView(
          padding: const EdgeInsets.all(22),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(
              field(rfq, 'publicNumber'),
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: StatusPill(field(rfq, 'status')),
            ),
            Section(SplyzoLanguageScope.of(c).requestedMaterials),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: rows(rfq['items'])
                    .map(
                      (i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          '${i['description']}\n${i['quantity']} ${i['unitCode']}',
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            Section(SplyzoLanguageScope.of(c).supplierQuotations),
            if (quotes.isEmpty)
              EmptyState(
                SplyzoLanguageScope.of(c).waitingSupplierQuotations,
                SplyzoLanguageScope.of(c)
                    .invitedSuppliersSubmitPricesDeliveryTerms,
              ),
            ...quotes.map(
              (q) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              field(q, 'quoteNumber'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          StatusPill(field(q, 'status')),
                        ],
                      ),
                      const SizedBox(height: 14),
                      totals(c, q),
                      if (q['deliveryTerms'] != null)
                        Text(
                          field(q, 'deliveryTerms'),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      if (q['validUntil'] != null)
                        Text(
                          SplyzoLanguageScope.of(c).validUntilLine(
                            field(q, 'validUntil').split('T').first,
                          ),
                          style: const TextStyle(color: muted, fontSize: 11),
                        ),
                      const SizedBox(height: 16),
                      if (rows(
                        q['lines'],
                      ).any((line) => line['listingId'] == null))
                        Text(
                          SplyzoLanguageScope.of(
                            c,
                          ).provisionalQuotationSupplierMustLinkApproved,
                        ),
                      if (q['status'] == 'SUBMITTED' &&
                          rfq['status'] == 'OPEN' &&
                          rows(
                            q['lines'],
                          ).every((line) => line['listingId'] != null))
                        ActionButton(
                          SplyzoLanguageScope.of(c).acceptQuotation,
                          () async {
                            if (!await confirm(
                              c,
                              SplyzoLanguageScope.of(c)
                                  .acceptThisQuotationQuestion,
                              SplyzoLanguageScope.of(c)
                                  .reviewMaterialUnitsFreightDelivery,
                            )) {
                              return;
                            }
                            await api.call(
                              '/api/v2/rfqs/$id/quotes/${q['id']}/award',
                              method: 'POST',
                              body: {},
                            );
                            reload();
                          },
                        ),
                      if (q['status'] == 'SUBMITTED' &&
                          rfq['status'] == 'OPEN' &&
                          rows(
                            q['lines'],
                          ).any((line) => line['listingId'] == null))
                        if (q['revisionRequested'] == true)
                          Text(
                            SplyzoLanguageScope.of(
                              c,
                            ).updateRequestedWaitSupplierSRevised,
                          )
                        else
                          ActionButton(
                            SplyzoLanguageScope.of(
                              c,
                            ).askSupplierUpdateQuote,
                            () async {
                              if (!await confirm(
                                c,
                                c.splyzo.requestStockedRevision,
                                c.splyzo
                                    .supplierMustLinkApprovedStockedOffersThis,
                              )) {
                                return;
                              }
                              await api.call(
                                '/api/v2/rfqs/$id/open',
                                method: 'POST',
                                body: {'quoteId': q['id']},
                              );
                              reload();
                            },
                          ),
                      if (q['status'] == 'ACCEPTED' &&
                          rows(
                            q['lines'],
                          ).any((line) => line['listingId'] == null))
                        ActionButton(
                          SplyzoLanguageScope.of(
                            c,
                          ).requestStockedRevision2,
                          () async {
                            if (!await confirm(
                              c,
                              c.splyzo.reopenThisQuotation,
                              c.splyzo.anyUnpaidProvisionalOrderWillBeCancelled,
                            )) {
                              return;
                            }
                            await api.call(
                              '/api/v2/rfqs/$id/open',
                              method: 'POST',
                              body: {},
                            );
                            reload();
                          },
                        ),
                      if (q['status'] == 'ACCEPTED' &&
                          rows(
                            q['lines'],
                          ).every((line) => line['listingId'] != null))
                        ActionButton(
                          SplyzoLanguageScope.of(c).continueCheckout2,
                          () async => push(
                            c,
                            CheckoutPage(
                              cartVersion: 0,
                              rfqId: id,
                              acceptedQuoteId: field(q, 'id'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (['DRAFT', 'OPEN'].contains(rfq['status']))
              ActionButton(
                SplyzoLanguageScope.of(c).cancelRequest,
                () async {
                  if (!await confirm(
                    c,
                    SplyzoLanguageScope.of(c).cancelThisRequestQuestion,
                    SplyzoLanguageScope.of(c).suppliersWillNoLongerBeAble,
                  )) {
                    return;
                  }
                  await api.call(
                    '/api/v2/rfqs/$id/cancel',
                    method: 'POST',
                    body: {},
                  );
                  reload();
                },
                tonal: true,
              ),
            const SizedBox(height: 25),
          ],
        );
      },
    );
  }
}
