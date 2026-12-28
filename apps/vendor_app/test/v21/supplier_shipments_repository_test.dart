import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/orders/supplier_orders_repository.dart';
import 'package:vendor_app/v21/shipments/supplier_shipments_repository.dart';
import 'package:vendor_app/v21/shipments/supplier_shipments_view.dart';
import 'package:vendor_app/v21/inventory/supplier_inventory_repository.dart';
import 'package:vendor_app/v21/design/buildto_theme.dart';

const supplier = '123e4567-e89b-42d3-a456-426614174000';
const orderId = '123e4567-e89b-42d3-a456-426614174001';
const purchaseId = '123e4567-e89b-42d3-a456-426614174002';
const lineId = '123e4567-e89b-42d3-a456-426614174003';
const warehouseId = '123e4567-e89b-42d3-a456-426614174004';
const shipmentId = '123e4567-e89b-42d3-a456-426614174005';
const shipmentLineId = '123e4567-e89b-42d3-a456-426614174006';

Map<String, Object?> orderDto() => {
      'id': orderId,
      'purchaseOrderId': purchaseId,
      'status': 'CONFIRMED',
      'createdAt': '2026-11-06T04:00:00.000Z',
      'totalPaise': '100000',
      'items': [
        {
          'id': lineId,
          'sku': 'BAG-CEMENT',
          'quantity': '40.000',
          'unitCode': 'BAG'
        }
      ],
    };

Map<String, Object?> shipmentDto({String status = 'PLANNED'}) => {
      'id': shipmentId,
      'shipmentNumber': 'SH-1001',
      'supplierOrderId': orderId,
      'supplierId': supplier,
      'warehouseId': warehouseId,
      'status': status,
      'carrierName': null,
      'trackingReference': null,
      'handoverVerified': status == 'DELIVERED',
      'createdAt': '2026-11-06T04:10:00.000Z',
      'deliveredAt': status == 'DELIVERED' ? '2026-11-06T07:10:00.000Z' : null,
      'items': [
        {
          'id': shipmentLineId,
          'orderItemId': lineId,
          'quantity': '40.000',
          'deliveredQty': status == 'DELIVERED' ? '40.000' : '0',
          'rejectedQty': '0'
        }
      ],
      'events': <Object>[],
    };
http.Response ok(Object? data, {int status = 200}) =>
    http.Response(jsonEncode({'data': data}), status);
/// Batch 8 cursor-page envelope for list endpoints.
Map<String, Object?> paged(Object? items,
        {String? nextCursor, bool truncated = false}) =>
    {
      'items': items,
      'nextCursor': nextCursor,
      'hasMore': truncated,
      'truncated': truncated,
    };


SupplierShipmentsRepository repo(http.Client transport) =>
    SupplierShipmentsRepository(SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'clerk-session',
      httpClient: transport,
    ));

void main() {
  test('read scoped shipment and exact quantities', () async {
    final service = repo(MockClient((req) async {
      expect(req.url.path,
          '/api/v2/suppliers/$supplier/orders/$orderId/shipments');
      return ok([shipmentDto()]);
    }));
    final rows = await service.list(supplier, orderId);
    expect(rows.single.status, SupplierShipmentStatus.planned);
    expect(rows.single.items.single.quantity, '40.000');
    expect(
        () => SupplierShipment.parse({
              ...shipmentDto(),
              'supplierId': purchaseId,
            }, supplierId: supplier, orderId: orderId),
        throwsFormatException);
  });

  test('plan shipment uses stable idempotency and warehouse item allocation',
      () async {
    final order = SupplierOrder.parse(orderDto());
    final service = repo(MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.headers['Idempotency-Key'], 'shipment-intent-42');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['warehouseId'], warehouseId);
      expect(body['lines'], [
        {'orderItemId': lineId, 'quantity': '12.500'}
      ]);
      return ok({
        ...shipmentDto(),
        'items': [
          {
            'id': shipmentLineId,
            'orderItemId': lineId,
            'quantity': '12.500',
            'deliveredQty': '0',
            'rejectedQty': '0'
          }
        ]
      }, status: 201);
    }));
    final created = await service.plan(
      supplierId: supplier,
      order: order,
      warehouseId: warehouseId,
      lines: [const SupplierShipmentPlanLine(lineId, '12.500')],
      intent: 'shipment-intent-42',
    );
    expect(created.status, SupplierShipmentStatus.planned);
  });

  test('progress only permits next server state', () async {
    final shipment = SupplierShipment.parse(shipmentDto(),
        supplierId: supplier, orderId: orderId);
    final service = repo(MockClient((req) async {
      expect(req.url.path.endsWith('/pack'), isTrue);
      return ok({'id': shipmentId, 'status': 'PACKED', 'replayed': false});
    }));
    final done = await service.progress(
        supplierId: supplier, shipment: shipment, stage: 'pack');
    expect(done.status, SupplierShipmentStatus.packed);
    await expectLater(
        service.progress(
            supplierId: supplier, shipment: shipment, stage: 'dispatch'),
        throwsStateError);
  });

  test('customer-issued OTP only; wrong code never treated as delivery',
      () async {
    final shipment = SupplierShipment.parse(
        shipmentDto(status: 'OUT_FOR_DELIVERY'),
        supplierId: supplier,
        orderId: orderId);
    final service = repo(MockClient((req) async {
      expect(req.url.path.endsWith('/handover'), isTrue);
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['method'], 'OTP');
      expect(body['otp'], '123456');
      return http.Response('{"error":{"code":"OTP_INCORRECT"}}', 422);
    }));
    await expectLater(
        service.verifyCustomerOtp(
          supplierId: supplier,
          shipment: shipment,
          otp: '123456',
        ),
        throwsA(isA<SupplierV21Exception>().having(
            (e) => e.problem, 'problem', SupplierV21Problem.validation)));
    await expectLater(
        service.verifyCustomerOtp(
          supplierId: supplier,
          shipment: shipment,
          otp: '12345',
        ),
        throwsFormatException);
  });

  test('full rejection requires reasons and preserves verified failed status',
      () async {
    final shipment = SupplierShipment.parse(
        shipmentDto(status: 'OUT_FOR_DELIVERY'),
        supplierId: supplier,
        orderId: orderId);
    var calls = 0;
    final service = repo(MockClient((req) async {
      calls++;
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['method'], 'OTP');
      expect(body['otp'], '123456');
      expect(body['lines'], [
        {
          'orderItemId': lineId,
          'deliveredQty': '0',
          'rejectedQty': '40',
          'rejectionReason': 'DAMAGED'
        }
      ]);
      return ok({
        'id': shipmentId,
        'status': 'FAILED',
        'replayed': calls > 1,
      });
    }));
    await expectLater(
        service.verifyCustomerOtp(
          supplierId: supplier,
          shipment: shipment,
          otp: '123456',
          acceptedQuantities: {lineId: '0'},
        ),
        throwsFormatException);
    expect(calls, 0);
    for (var i = 0; i < 2; i++) {
      final result = await service.verifyCustomerOtp(
        supplierId: supplier,
        shipment: shipment,
        otp: '123456',
        acceptedQuantities: {lineId: '0'},
        rejectionReasons: {lineId: 'DAMAGED'},
      );
      expect(result.status, SupplierShipmentStatus.failed);
      expect(result.replayed, i == 1);
    }
    final failed = SupplierShipment.parse({
      ...shipmentDto(status: 'FAILED'),
      'handoverVerified': true,
      'failureReview': {
        'caseId': purchaseId,
        'caseNumber': 'SUP-SH-1001',
      },
      'items': [
        {
          'id': shipmentLineId,
          'orderItemId': lineId,
          'quantity': '40',
          'deliveredQty': '0',
          'rejectedQty': '40'
        }
      ],
    }, supplierId: supplier, orderId: orderId);
    expect(failed.status, SupplierShipmentStatus.failed);
    expect(failed.failureCaseNumber, 'SUP-SH-1001');
    expect(failed.deliveredAt, isNull);
    expect(failed.items.single.rejectedQty, '40');
    expect(failed.rejectionReviewRequired, isTrue);
  });

  test('only explicit disposition clears the review hold', () {
    for (final decision in ['PENDING', 'REPLACE', 'LEAVE_UNDELIVERED']) {
      final failed = SupplierShipment.parse({
        ...shipmentDto(status: 'FAILED'),
        'handoverVerified': true,
        'failureReview': {
          'caseId': purchaseId,
          'caseNumber': 'SUP-SH-1001',
          'disposition': decision,
          if (decision == 'REPLACE') 'replacementShipmentId': orderId,
        },
        'items': [
          {
            'id': shipmentLineId,
            'orderItemId': lineId,
            'quantity': '40',
            'deliveredQty': '0',
            'rejectedQty': '40'
          }
        ],
      }, supplierId: supplier, orderId: orderId);
      expect(failed.rejectionReviewRequired, decision == 'PENDING');
      expect(failed.status, SupplierShipmentStatus.failed);
      expect(failed.deliveredAt, isNull);
    }
  });

  testWidgets('delivery planning asks for an explicit quantity on a phone',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var writes = 0;
    final client = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'fixture',
      httpClient: MockClient((req) async {
        if (req.method == 'POST') {
          writes++;
          final body = jsonDecode(req.body);
          expect(body['warehouseId'], warehouseId);
          expect(body['lines'], [
            {'orderItemId': lineId, 'quantity': '12'}
          ]);
          return ok({
            ...shipmentDto(),
            'items': [
              {
                'id': shipmentLineId,
                'orderItemId': lineId,
                'quantity': '12',
                'deliveredQty': '0',
                'rejectedQty': '0',
              }
            ],
          }, status: 201);
        }
        if (req.url.path.endsWith('/warehouses')) {
          return ok(paged([
            {
              'id': warehouseId,
              'supplierId': supplier,
              'code': 'YARD-1',
              'name': 'Hyderabad yard',
              'active': true,
            }
          ]));
        }
        expect(req.url.path.endsWith('/shipments'), isTrue);
        return ok(<Object>[]);
      }),
    );
    addTearDown(client.close);
    await tester.pumpWidget(MaterialApp(
      theme: BuildToTheme.light(),
      home: Scaffold(
          body: SupplierShipmentsView(
        supplierId: supplier,
        order: SupplierOrder.parse(orderDto()),
        repository: SupplierShipmentsRepository(client),
        inventory: SupplierInventoryRepository(client),
        canFulfill: true,
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan a delivery'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    final quantity =
        find.byKey(const ValueKey('shipment-plan-quantity-$lineId'));
    await tester.ensureVisible(quantity);
    expect(tester.widget<TextField>(quantity).controller!.text, isEmpty);
    await tester.tap(find.text('Create delivery'));
    await tester.pumpAndSettle();
    expect(writes, 0);
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '41');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create delivery'));
    await tester.pumpAndSettle();
    expect(writes, 0);
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '12');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create delivery'));
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed shipment displays review case and blocks new allocation',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = SupplierV21Api(
      origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
      token: () async => 'clerk-session',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/warehouses')) {
          return ok(paged([
            {
              'id': warehouseId,
              'supplierId': supplier,
              'code': 'YARD-1',
              'name': 'Hyderabad yard',
              'active': true,
            },
          ]));
        }
        expect(req.url.path.endsWith('/shipments'), isTrue);
        return ok([
          {
            ...shipmentDto(status: 'FAILED'),
            'handoverVerified': true,
            'failureReview': {
              'caseId': purchaseId,
              'caseNumber': 'SUP-SH-1001',
            },
            'items': [
              {
                'id': shipmentLineId,
                'orderItemId': lineId,
                'quantity': '40',
                'deliveredQty': '0',
                'rejectedQty': '40'
              }
            ],
          },
        ]);
      }),
    );
    addTearDown(client.close);
    await tester.pumpWidget(MaterialApp(
        theme: BuildToTheme.light(),
        home: Scaffold(
            body: SupplierShipmentsView(
          supplierId: supplier,
          order: SupplierOrder.parse(orderDto()),
          repository: SupplierShipmentsRepository(client),
          inventory: SupplierInventoryRepository(client),
          canFulfill: true,
        ))));
    await tester.pumpAndSettle();
    expect(find.text('Shipment review required'), findsOneWidget);
    expect(find.text('Plan a delivery'), findsNothing);
    final list = find.byKey(const Key('supplier-shipments-loaded'));
    final review = find.text('Support case: SUP-SH-1001');
    final quantities = find.text('Accepted: 0 · Rejected: 40');
    await tester.scrollUntilVisible(review, 150,
        scrollable:
            find.descendant(of: list, matching: find.byType(Scrollable)));
    await tester.ensureVisible(quantities);
    await tester.ensureVisible(review);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(list);
    for (final evidence in [review, quantities]) {
      expect(evidence.hitTestable(), findsOneWidget);
      final bounds = tester.getRect(evidence);
      expect(bounds.left, greaterThanOrEqualTo(viewport.left));
      expect(bounds.right, lessThanOrEqualTo(viewport.right));
      expect(bounds.top, greaterThanOrEqualTo(viewport.top));
      expect(bounds.bottom, lessThanOrEqualTo(viewport.bottom));
    }
    expect(find.text('Plan a delivery'), findsNothing);
    expect(find.text('Delivery confirmed.'), findsNothing);
    expect(find.text('Confirm delivery with OTP'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final status in ['CANCELLED', 'PLANNED', 'UNKNOWN']) {
    testWidgets('replacement next step reflects $status on a phone',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = SupplierV21Api(
        origin: Uri.parse('https://buildto-v21-staging.onrender.com'),
        token: () async => 'clerk-session',
        httpClient: MockClient((req) async {
          expect(req.method, 'GET');
          if (req.url.path.endsWith('/warehouses')) {
            return ok(paged([
              {
                'id': warehouseId,
                'supplierId': supplier,
                'code': 'YARD-1',
                'name': 'Hyderabad yard',
                'active': true,
              },
            ]));
          }
          expect(req.url.path.endsWith('/shipments'), isTrue);
          return ok([
            {
              ...shipmentDto(status: 'FAILED'),
              'handoverVerified': true,
              'failureReview': {
                'caseId': purchaseId,
                'caseNumber': 'SUP-SH-1001',
                'disposition': 'REPLACE',
                'replacementShipmentId': orderId,
                'note': 'Private staff note',
              },
              'items': [
                {
                  'id': shipmentLineId,
                  'orderItemId': lineId,
                  'quantity': '40',
                  'deliveredQty': '0',
                  'rejectedQty': '40'
                }
              ],
            },
            if (status != 'UNKNOWN')
              {
                ...shipmentDto(status: status),
                'id': orderId,
                'shipmentNumber': 'SH-REPLACEMENT',
                'replacementForShipmentId': shipmentId,
              },
          ]));
        }),
      );
      addTearDown(client.close);
      await tester.pumpWidget(MaterialApp(
          theme: BuildToTheme.light(),
          home: Scaffold(
              body: SupplierShipmentsView(
            supplierId: supplier,
            order: SupplierOrder.parse(orderDto()),
            repository: SupplierShipmentsRepository(client),
            inventory: SupplierInventoryRepository(client),
            canFulfill: true,
          ))));
      await tester.pumpAndSettle();
      final list = find.byKey(const Key('supplier-shipments-loaded'));
      final review = find.text('Support case: SUP-SH-1001');
      final message = find.text(switch (status) {
        'CANCELLED' =>
          'Replacement cancelled. Contact Support with this case reference for next steps.',
        'PLANNED' =>
          'Replacement planned. Open the assigned shipment to confirm packing.',
        _ =>
          'Replacement status unavailable. Refresh shipments or contact Support with this case reference.',
      });
      await tester.scrollUntilVisible(review, 150,
          scrollable:
              find.descendant(of: list, matching: find.byType(Scrollable)));
      await tester.ensureVisible(message);
      await tester.pumpAndSettle();
      expect(review.hitTestable(), findsOneWidget);
      expect(message.hitTestable(), findsOneWidget);
      expect(find.textContaining('Private staff note'), findsNothing);
      expect(find.text('Confirm delivery with OTP'), findsNothing);
      if (status != 'UNKNOWN') {
        final card = find.text('SH-REPLACEMENT');
        await tester.scrollUntilVisible(card, 150,
            scrollable:
                find.descendant(of: list, matching: find.byType(Scrollable)));
        await tester.pumpAndSettle();
        final label = find.text(status == 'PLANNED'
            ? 'Confirm packed'
            : 'Replacement cancelled. Contact Support for next steps.');
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        expect(label.hitTestable(), findsOneWidget);
        expect(find.text('Cancel shipment'), findsNothing);
        if (status == 'CANCELLED') {
          expect(find.text('Confirm packed'), findsNothing);
          expect(find.text('Confirm dispatch'), findsNothing);
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('invalid shipment quantity cannot exceed order line', () async {
    final service =
        repo(MockClient((req) async => ok(shipmentDto(), status: 201)));
    await expectLater(
        service.plan(
          supplierId: supplier,
          order: SupplierOrder.parse(orderDto()),
          warehouseId: warehouseId,
          lines: [const SupplierShipmentPlanLine(lineId, '40.001')],
          intent: 'some-idempotency',
        ),
        throwsFormatException);
  });
}
