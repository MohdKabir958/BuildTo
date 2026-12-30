import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/api/supplier_v21_models.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';
import 'package:vendor_app/v21/dashboard/supplier_dashboard_repository.dart';

const supplierId = '123e4567-e89b-12d3-a456-426614174000';

String uuid(int i) =>
    '123e4567-e89b-12d3-a456-${i.toRadixString(16).padLeft(12, '0')}';

Map<String, Object?> order(int i) => {
      'id': uuid(i + 1),
      'status': 'PENDING_ACCEPTANCE',
      'totalPaise': '1000',
      'createdAt': '2026-11-05T09:00:00.000Z',
      'items': [
        {'id': uuid(9000 + i), 'sku': 'SKU-$i', 'quantity': '1', 'unitCode': 'BAG'}
      ],
    };

SupplierDashboardRepository repoWithOrders(int count) =>
    SupplierDashboardRepository(
      SupplierV21Api(
        origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
        token: () async => 'token',
        httpClient: MockClient((request) async {
          final Object data = request.url.path.endsWith('/orders')
              ? [for (var i = 0; i < count; i++) order(i)]
              : <Object?>[];
          return http.Response(
            jsonEncode({'data': data, 'requestId': 'r'}),
            200,
          );
        }),
      ),
    );

void main() {
  test('supplierPageItems bare-array boundaries 99/100/101, missing meta', () {
    List<Map<String, String>> rows(int n) =>
        [for (var i = 0; i < n; i++) {'id': 'row-$i'}];
    expect(supplierPageItems(rows(99)).truncated, isFalse);
    expect(supplierPageItems(rows(100)).truncated, isTrue);
    expect(supplierPageItems(rows(101)).truncated, isTrue);
    expect(
      () => supplierPageItems({
        'items': [
          {'id': 'a'}
        ],
      }),
      throwsFormatException,
    );
  });

  test('dashboard bare-array orders: 99 exact, 100 bounded, 101 rejected',
      () async {
    final exact = await repoWithOrders(99)
        .load(supplierId: supplierId, role: SupplierV21Role.owner);
    expect(exact.awaitingAcceptance.value, 99);
    expect(exact.awaitingAcceptance.bounded, isFalse);
    expect(exact.awaitingAcceptance.label, '99');

    final bounded = await repoWithOrders(100)
        .load(supplierId: supplierId, role: SupplierV21Role.owner);
    expect(bounded.awaitingAcceptance.value, 100);
    expect(bounded.awaitingAcceptance.bounded, isTrue);
    expect(bounded.awaitingAcceptance.label, '100+');

    await expectLater(
      repoWithOrders(101)
          .load(supplierId: supplierId, role: SupplierV21Role.owner),
      throwsFormatException,
    );
  });
}
