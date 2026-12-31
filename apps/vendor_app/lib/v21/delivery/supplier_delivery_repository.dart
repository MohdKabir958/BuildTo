import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import 'supplier_delivery_models.dart';

class AvailabilityPendingStore {
  const AvailabilityPendingStore(this.storage, this.scope);
  final FlutterSecureStorage storage;
  final String? Function() scope;
  String key(String supplier) {
    final actor = scope();
    if (actor == null || actor.isEmpty) {
      throw StateError('Account not verified');
    }
    return 'splyzo.availability.v1.${base64Url.encode(utf8.encode('$actor|$supplier'))}';
  }

  Future<Map<String, dynamic>?> read(String key) async {
    final raw = await storage.read(key: key);
    return raw == null ? null : catalogObject(jsonDecode(raw));
  }

  Future<void> write(String key, Map<String, Object?> value) =>
      storage.write(key: key, value: jsonEncode(value));
  Future<void> clear(String key) => storage.delete(key: key);
}

/// A supplier can enable only an admin-approved city/PIN area. The server
/// remains authoritative for serviceability and final checkout freight.
class SupplierDeliveryRepository {
  const SupplierDeliveryRepository(this.client, {this.pendingStore});
  final SupplierV21Api client;
  final AvailabilityPendingStore? pendingStore;

  String _scope(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/delivery';

  String _availability(String supplierId, String kind) {
    if (!['schedules', 'slas'].contains(kind)) {
      throw ArgumentError('Unknown availability kind');
    }
    return '/api/v2/suppliers/${catalogId(supplierId)}/availability/$kind';
  }

  Future<bool> supportsAvailabilityRetry() async {
    final data = (await client.get('/api/v2/system')).requireObject();
    final capabilities = data['capabilities'];
    return data['apiVersion'] == 'v2' &&
        capabilities is List &&
        capabilities.contains('availability.supplier-idempotency');
  }

  Future<Map<String, dynamic>> availability(
    String supplierId,
    String kind,
    int page,
  ) async {
    final response = await client.get(
      _availability(supplierId, kind),
      query: {'page': page.toString()},
    );
    final data = catalogObject(response.data);
    final rows = catalogList(
      data['items'],
      catalogObject,
      (Map<String, dynamic> row) => catalogId(row['id']),
      max: 50,
    );
    for (final row in rows) {
      if (row['supplierId'] != supplierId ||
          !['DRAFT', 'APPROVED', 'REJECTED'].contains(row['reviewStatus'])) {
        throw const FormatException('Invalid availability record');
      }
    }
    final next = data['nextPage'];
    if (next != null && next != page + 1) {
      throw const FormatException('Invalid availability page');
    }
    return {'items': rows, 'nextPage': next};
  }

  Future<void> submitAvailability(
    String supplierId,
    String kind,
    Map<String, Object?> body,
    String key,
  ) async {
    final row = catalogObject(
      (await client.request(
        'POST',
        _availability(supplierId, kind),
        body: body,
        idempotencyKey: key,
      ))
          .data,
    );
    catalogId(row['id']);
    if (row['supplierId'] != supplierId ||
        !['DRAFT', 'APPROVED', 'REJECTED'].contains(row['reviewStatus'])) {
      throw const FormatException('Availability submission not confirmed');
    }
  }

  String _checkoutDelivery(String supplierId) =>
      '/api/v2/suppliers/${catalogId(supplierId)}/checkout-delivery';

  Future<Map<String, dynamic>> checkoutRequests(
    String supplierId, {
    String? cursor,
  }) async {
    final result = await client.get(
      _checkoutDelivery(supplierId),
      query: {if (cursor != null) 'cursor': catalogId(cursor)},
    );
    final data = result.requireObject();
    final items = catalogList(
      data['items'],
      catalogObject,
      (Map<String, dynamic> row) => catalogId(row['quoteId']),
      max: 50,
    );
    for (final row in items) {
      catalogObject(row['location']);
      final lines = row['items'];
      if (lines is! List<dynamic> || lines.length > 100) {
        throw const FormatException('Invalid checkout request lines');
      }
      for (final raw in lines) {
        final line = catalogObject(raw);
        catalogString(line['name'], max: 240);
        final quantity = line['quantity'];
        if (quantity is String) {
          catalogString(quantity, max: 40);
        } else if (quantity is! num || !quantity.isFinite) {
          throw const FormatException('Invalid checkout request quantity');
        }
        catalogString(line['unitCode'], max: 20);
      }
      if (row['confirmation'] != null) catalogObject(row['confirmation']);
    }
    return {
      'items': items,
      'nextCursor':
          data['nextCursor'] == null ? null : catalogId(data['nextCursor']),
    };
  }

  Future<void> confirmCheckout(
    String supplierId,
    String quoteId,
    DateTime from,
    DateTime until,
  ) async {
    if (!from.isAfter(DateTime.now()) || !until.isAfter(from)) {
      throw const FormatException('Choose a future delivery window');
    }
    final result = await client.request(
      'POST',
      '${_checkoutDelivery(supplierId)}/${catalogId(quoteId)}/confirm',
      body: {
        'deliveryFrom': from.toUtc().toIso8601String(),
        'deliveryUntil': until.toUtc().toIso8601String(),
      },
    );
    final data = result.requireObject();
    if (data['supplierId'] != supplierId ||
        data['revokedAt'] != null ||
        DateTime.tryParse('${data['deliveryFrom']}') != from.toUtc() ||
        DateTime.tryParse('${data['deliveryUntil']}') != until.toUtc()) {
      throw const FormatException('Confirmation did not match');
    }
    catalogId(data['id']);
  }

  Future<void> revokeCheckout(String supplierId, String quoteId) async {
    final result = await client.request(
      'POST',
      '${_checkoutDelivery(supplierId)}/${catalogId(quoteId)}/revoke',
      body: {},
    );
    final data = result.requireObject();
    if (data['supplierId'] != supplierId || data['revokedAt'] == null) {
      throw const FormatException('Revocation was not confirmed');
    }
  }

  Future<List<SupplierCity>> cities() async => supplierAllPages(
        (cursor) async => (await client.get(
          '/api/v2/delivery/cities',
          query: cursor == null ? null : {'cursor': cursor},
        ))
            .data,
        (data) => deliveryPageRows(
          data,
          SupplierCity.parse,
          (SupplierCity city) => city.id,
        ),
        maxItems: 1000,
        idOf: (SupplierCity city) => city.id,
      );

  Future<List<SupplierArea>> areas(String cityId) async {
    final validCity = catalogId(cityId);
    return supplierAllPages(
      (cursor) async => (await client.get(
        '/api/v2/delivery/areas',
        query: {'cityId': validCity, if (cursor != null) 'cursor': cursor},
      ))
          .data,
      (data) => deliveryPageRows(
        data,
        (raw) => SupplierArea.parse(raw, validCity),
        (SupplierArea area) => area.id,
      ),
      maxItems: 1000,
      idOf: (SupplierArea area) => area.id,
    );
  }

  Future<List<SupplierCoverage>> coverage(String supplierId) async =>
      supplierAllPages(
        (cursor) async => (await client.get(
          _scope(supplierId),
          query: cursor == null ? null : {'cursor': cursor},
        ))
            .data,
        (data) => deliveryPageRows(
          data,
          SupplierCoverage.parse,
          (SupplierCoverage coverage) => coverage.areaId,
        ),
        maxItems: 1000,
        idOf: (SupplierCoverage coverage) => coverage.areaId,
      );

  Future<void> setCoverage({
    required String supplierId,
    required String areaId,
    required bool active,
    required String minimumPaise,
  }) async {
    final value = deliveryPaise(minimumPaise);
    final response = await client.request(
      'PUT',
      '${_scope(supplierId)}/areas/${catalogId(areaId)}',
      body: {'active': active, 'minimumPaise': value},
    );
    final result = catalogObject(response.data);
    if (catalogId(result['supplierId']) != supplierId ||
        catalogId(result['areaId']) != areaId ||
        result['active'] != active ||
        deliveryPaise(result['minimumPaise']) != value) {
      throw const FormatException('Coverage confirmation did not match');
    }
  }

  Future<void> configureFreightRate(
    String supplierId,
    String areaId,
    Map<String, Object?> tariff,
  ) async {
    final response = await client.request(
      'PUT',
      '${_scope(supplierId)}/areas/${catalogId(areaId)}/freight-rate',
      body: tariff,
    );
    final result = catalogObject(response.data);
    catalogId(result['id']);
    if (result['quoteRequired'] != true) {
      throw const FormatException('Freight tariff was not confirmed');
    }
  }

  Future<SupplierFlatRate> configureFlatRate({
    required String supplierId,
    required String areaId,
    required String baseFeePaise,
    required String handlingFeePaise,
    String? freeAbovePaise,
  }) async {
    deliveryPaise(baseFeePaise);
    deliveryPaise(handlingFeePaise);
    if (BigInt.parse(baseFeePaise) + BigInt.parse(handlingFeePaise) >
        BigInt.from(100000000000)) {
      throw const FormatException('Delivery fee exceeds supported limit');
    }
    if (freeAbovePaise != null) deliveryPaise(freeAbovePaise);
    final response = await client.request(
      'PUT',
      '${_scope(supplierId)}/areas/${catalogId(areaId)}/flat-rate',
      body: {
        'baseFeePaise': baseFeePaise,
        'handlingFeePaise': handlingFeePaise,
        'freeAbovePaise': freeAbovePaise,
      },
    );
    final result = catalogObject(response.data);
    if (catalogId(result['supplierId']) != supplierId ||
        catalogId(result['areaId']) != areaId ||
        result['active'] != true) {
      throw const FormatException('Delivery rate confirmation failed');
    }
    final rate = SupplierFlatRate.parse(result);
    if (rate.basePaise != baseFeePaise ||
        rate.handlingPaise != handlingFeePaise ||
        rate.freeAbovePaise != freeAbovePaise) {
      throw const FormatException('Delivery rate confirmation changed');
    }
    return rate;
  }
}
