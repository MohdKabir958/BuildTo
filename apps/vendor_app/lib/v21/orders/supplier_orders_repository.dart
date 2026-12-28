import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import '../dashboard/supplier_dashboard_models.dart';
import '../delivery/supplier_delivery_models.dart';

class SupplierOrderLine {
  const SupplierOrderLine({
    required this.id,
    required this.sku,
    required this.quantity,
    required this.unitCode,
    this.name,
    this.unitPrice,
    this.discountPaise,
    this.lineTotalPaise,
    this.dailyDealId,
    this.returnTerms,
  });
  final String id, sku, quantity, unitCode;
  final String? name, unitPrice, discountPaise, lineTotalPaise, dailyDealId;
  final SupplierOrderReturnTerms? returnTerms;

  factory SupplierOrderLine.parse(Object? value) {
    final json = catalogObject(value);
    final sku = catalogString(json['sku'], max: 120);
    final unitCode = catalogString(json['unitCode'], max: 20);
    if (!RegExp(r'^[A-Z0-9][A-Z0-9._-]*$').hasMatch(unitCode)) {
      throw const FormatException('Invalid order unit');
    }
    return SupplierOrderLine(
      id: catalogId(json['id']),
      sku: sku,
      quantity: catalogQty(json['quantity']),
      unitCode: unitCode,
      name: json['name'] == null ? null : catalogString(json['name'], max: 240),
      unitPrice:
          json['unitPrice'] == null ? null : catalogPrice(json['unitPrice']),
      discountPaise: json['discountPaise'] == null
          ? null
          : deliveryPaise(json['discountPaise']),
      lineTotalPaise: json['lineTotalPaise'] == null
          ? null
          : deliveryPaise(json['lineTotalPaise']),
      dailyDealId:
          json['dailyDealId'] == null ? null : catalogId(json['dailyDealId']),
      returnTerms: SupplierOrderReturnTerms.parse(
          json['returnPolicyVersionId'], json['returnPolicySnapshot']),
    );
  }
}

class SupplierOrderReturnTerms {
  const SupplierOrderReturnTerms(
      {required this.id,
      required this.title,
      required this.version,
      required this.returnsAllowed,
      required this.exchangeAllowed,
      required this.windowDays,
      required this.conditions,
      required this.exclusions,
      required this.supportInstructions});
  final String id, title, conditions, exclusions, supportInstructions;
  final int version;
  final int? windowDays;
  final bool returnsAllowed, exchangeAllowed;
  static SupplierOrderReturnTerms? parse(Object? id, Object? snapshot) {
    if (id == null && snapshot == null) return null;
    final row = catalogObject(snapshot);
    final key = catalogId(id);
    if (catalogId(row['id']) != key ||
        row['returnsAllowed'] is! bool ||
        row['exchangeAllowed'] is! bool) {
      throw const FormatException('Invalid order return policy snapshot');
    }
    final returns = row['returnsAllowed'] as bool,
        exchange = row['exchangeAllowed'] as bool;
    final window =
        row['windowDays'] == null ? null : catalogInt(row['windowDays']);
    if ((returns || exchange) != (window != null)) {
      throw const FormatException('Invalid return window');
    }
    String terms(String field, int max) {
      final value = row[field];
      if (value is! String || value.trim().isEmpty || value.length > max) {
        throw const FormatException('Invalid return terms');
      }
      return value;
    }

    return SupplierOrderReturnTerms(
        id: key,
        title: catalogString(row['title'], max: 160),
        version: catalogInt(row['version']),
        returnsAllowed: returns,
        exchangeAllowed: exchange,
        windowDays: window,
        conditions: terms('conditions', 4000),
        exclusions: terms('exclusions', 4000),
        supportInstructions: terms('supportInstructions', 1000));
  }
}

class SupplierOrderContact {
  const SupplierOrderContact(
      {this.name,
      this.phone,
      this.locality,
      this.city,
      this.postalCode,
      this.instructions});
  final String? name, phone, locality, city, postalCode, instructions;
  static SupplierOrderContact? parse(Object? value) {
    if (value == null) return null;
    final json = catalogObject(value);
    String? text(String key) =>
        json[key] is String && (json[key] as String).isNotEmpty
            ? json[key] as String
            : null;
    return SupplierOrderContact(
      name: text('name'),
      phone: text('phone'),
      locality: text('locality'),
      city: text('city'),
      postalCode: text('postalCode'),
      instructions: text('instructions'),
    );
  }
}

class SupplierOrder {
  const SupplierOrder({
    required this.id,
    required this.purchaseOrderId,
    required this.status,
    required this.totalPaise,
    required this.createdAt,
    required this.items,
    this.canAccept,
    this.canRejectUnpaid,
    this.canReject,
    this.acceptanceBlockReason,
    this.siteAccessNotes,
    this.placedAt,
    this.acceptBy,
    this.deliveryFrom,
    this.deliveryUntil,
    this.customerContact,
  });
  final String id, purchaseOrderId, totalPaise;
  final DashboardOrderStatus status;
  final DateTime createdAt;
  final List<SupplierOrderLine> items;
  final bool? canAccept, canRejectUnpaid, canReject;
  final String? acceptanceBlockReason, siteAccessNotes;
  final DateTime? placedAt, acceptBy, deliveryFrom, deliveryUntil;
  final SupplierOrderContact? customerContact;

  bool get pending => status == DashboardOrderStatus.pendingAcceptance;

  factory SupplierOrder.parse(Object? value) {
    final json = catalogObject(value);
    final timestamp = catalogString(json['createdAt'], max: 40);
    final parsed = DateTime.tryParse(timestamp);
    if (parsed == null) {
      throw const FormatException('Invalid supplier order date');
    }
    for (final field in ['canAccept', 'canRejectUnpaid', 'canReject']) {
      if (json[field] != null && json[field] is! bool) {
        throw const FormatException('Invalid order eligibility');
      }
    }
    final items = deliveryRows(
      json['items'],
      SupplierOrderLine.parse,
      (SupplierOrderLine line) => line.id,
      max: 100,
    );
    if (items.isEmpty) {
      throw const FormatException('Order has no lines');
    }
    return SupplierOrder(
      id: catalogId(json['id']),
      purchaseOrderId: catalogId(json['purchaseOrderId']),
      status: DashboardOrderStatus.parse(json['status']),
      totalPaise: deliveryPaise(json['totalPaise']),
      createdAt: parsed,
      items: items,
      canAccept: json['canAccept'] as bool?,
      canRejectUnpaid: json['canRejectUnpaid'] as bool?,
      canReject: json['canReject'] as bool?,
      placedAt: DateTime.tryParse('${json['placedAt']}'),
      acceptBy: DateTime.tryParse('${json['acceptBy']}'),
      deliveryFrom: json['deliveryWindow'] is Map
          ? DateTime.tryParse(
              '${(json['deliveryWindow'] as Map)['deliveryFrom']}')
          : null,
      deliveryUntil: json['deliveryWindow'] is Map
          ? DateTime.tryParse(
              '${(json['deliveryWindow'] as Map)['deliveryUntil']}')
          : null,
      customerContact: SupplierOrderContact.parse(json['customerContact']),
      siteAccessNotes: json['siteAccessNotes'] as String?,
      acceptanceBlockReason: json['acceptanceBlockReason'] == null
          ? null
          : catalogString(json['acceptanceBlockReason']),
    );
  }
}

class SupplierOrderDecision {
  const SupplierOrderDecision({
    required this.id,
    required this.status,
    required this.replayed,
  });
  final String id;
  final DashboardOrderStatus status;
  final bool replayed;

  factory SupplierOrderDecision.parse(Object? value, String expectedId) {
    final json = catalogObject(value);
    if (catalogId(json['id']) != expectedId || json['replayed'] is! bool) {
      throw const FormatException('Unexpected order decision response');
    }
    return SupplierOrderDecision(
      id: expectedId,
      status: DashboardOrderStatus.parse(json['status']),
      replayed: json['replayed'] as bool,
    );
  }
}

/// All mutations are guarded by payment, supplier scope and committed stock on
/// the V2.1 server. A list entry does not prove payment eligibility.
class SupplierOrdersRepository {
  const SupplierOrdersRepository(this.client);
  final SupplierV21Api client;

  String _scope(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/orders';

  /// Backend default pagination: {items, nextCursor}. A legacy bare array
  /// is still accepted as a single exhausted page.
  Future<({List<SupplierOrder> items, String? nextCursor})> ordersPage(
      String supplierId,
      {String? cursor}) async {
    final data = (await client.get(_scope(supplierId),
            query: {if (cursor != null) 'cursor': cursor}))
        .data;
    if (data is List) {
      return (
        items: deliveryRows(
            data, SupplierOrder.parse, (SupplierOrder order) => order.id),
        nextCursor: null,
      );
    }
    final page = catalogObject(data);
    return (
      items: deliveryRows(page['items'], SupplierOrder.parse,
          (SupplierOrder order) => order.id),
      nextCursor:
          page['nextCursor'] is String ? page['nextCursor'] as String : null,
    );
  }

  Future<List<SupplierOrder>> orders(String supplierId) async =>
      (await ordersPage(supplierId)).items;

  Future<SupplierOrderDecision> accept(
      String supplierId, String supplierOrderId) async {
    final id = catalogId(supplierOrderId);
    final data = (await client
            .request('POST', '${_scope(supplierId)}/$id/accept', body: {}))
        .data;
    final result = SupplierOrderDecision.parse(data, id);
    if (result.status != DashboardOrderStatus.confirmed) {
      throw const FormatException('Order was not confirmed by the server');
    }
    return result;
  }

  /// Reject a pending order (unpaid or funded). Funded reject refunds the
  /// customer through the backend; the reason is audited.
  Future<SupplierOrderDecision> rejectUnpaid({
    required String supplierId,
    required String supplierOrderId,
    required String reason,
  }) async {
    final cleaned = reason.trim();
    if (cleaned.length < 12 ||
        cleaned.length > 200 ||
        cleaned.runes.any((code) => code < 32 || code == 127)) {
      throw const FormatException(
          'Provide an audit reason (12–200 characters)');
    }
    final id = catalogId(supplierOrderId);
    final data = (await client.request(
            'POST', '${_scope(supplierId)}/$id/reject',
            body: {'reason': cleaned}))
        .data;
    final result = SupplierOrderDecision.parse(data, id);
    if (result.status != DashboardOrderStatus.rejected) {
      throw const FormatException('Order refusal was not confirmed');
    }
    return result;
  }
}
