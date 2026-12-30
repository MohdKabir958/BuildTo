import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/notifications/supplier_notifications.dart';
import 'package:vendor_app/v21/orders/supplier_orders_repository.dart';

const _orderId = '11111111-1111-4111-8111-111111111111';
const _noticeId = '22222222-2222-4222-8222-222222222222';

SupplierV21Api _api(List<http.Request> seen) => SupplierV21Api(
      origin: Uri.parse('https://example.com'),
      token: () async => 'token',
      httpClient: MockClient((request) async {
        seen.add(request);
        if (request.url.path == '/api/v2/support/contact') {
          return http.Response(
              jsonEncode({
                'data': {
                  'configured': true,
                  'supportPhone': '+919876543210',
                  'supportWhatsapp': '+919876543210',
                }
              }),
              200);
        }
        if (request.method == 'POST') {
          return http.Response(
              jsonEncode({
                'data': {'id': _noticeId, 'read': true}
              }),
              200);
        }
        return http.Response(
            jsonEncode({
              'data': {
                'unreadCount': 1,
                'nextCursor': null,
                'items': [
                  {
                    'id': _noticeId,
                    'kind': 'ORDER',
                    'title': 'New order to accept',
                    'body': 'A paid or COD order is waiting.',
                    'deepLink': '/supplier/orders/$_orderId',
                    'payload': {
                      'supplierOrderId': _orderId,
                      'eventType': 'SUPPLIER_ORDER_READY_TO_ACCEPT',
                    },
                    'readAt': null,
                    'createdAt': '2026-12-28T04:00:00.000Z',
                  }
                ],
              }
            }),
            200);
      }),
    );

void main() {
  test('deepLink targets only known supplier routes', () {
    expect(supplierDeepLinkTarget('/supplier/orders/$_orderId'),
        SupplierDeepLinkTarget.orders);
    expect(supplierDeepLinkTarget('/supplier/checkout-requests/$_orderId'),
        SupplierDeepLinkTarget.checkoutRequests);
    expect(supplierDeepLinkTarget('/orders/$_orderId'),
        SupplierDeepLinkTarget.none);
    expect(supplierDeepLinkTarget('https://evil.example/x'),
        SupplierDeepLinkTarget.none);
    // Strict UUID single segment only.
    expect(supplierDeepLinkParse('/supplier/orders/$_orderId').id, _orderId);
    expect(supplierDeepLinkTarget('/supplier/orders/not-a-uuid'),
        SupplierDeepLinkTarget.none);
    expect(supplierDeepLinkTarget('/supplier/orders/$_orderId/extra'),
        SupplierDeepLinkTarget.none);
    expect(supplierDeepLinkTarget('/supplier/orders/$_orderId?x=1'),
        SupplierDeepLinkTarget.none);
    expect(supplierDeepLinkParse('/supplier-applications/$_orderId').target,
        SupplierDeepLinkTarget.applications);
  });

  test('badge cap 0/99/100', () {
    expect(supplierBadgeLabel(0), '');
    expect(supplierBadgeLabel(99), '99');
    expect(supplierBadgeLabel(100), '99+');
  });

  test('COD and application notices are localized, not server English', () {
    SupplierNotification notice(String event) => SupplierNotification(
          id: _noticeId,
          title: 'Server English title',
          body: 'Server English body',
          deepLink: '/supplier/orders/$_orderId',
          payload: {'eventType': event},
          createdAt: DateTime.utc(2026),
        );
    const hindi = SplyzoStrings(SplyzoLanguage.hindi);
    for (final event in [
      'COD_CHILD_CANCELLATION_OBLIGATION',
      'COD_COLLECTION_DISPUTED',
      'COD_COLLECTION_INDEPENDENTLY_VERIFIED',
      'SUPPLIER_APPLICATION_APPROVED',
      'SUPPLIER_APPLICATION_CHANGES_REQUESTED',
    ]) {
      final text = supplierNotificationText(notice(event), hindi);
      expect(text.title, isNot('Server English title'), reason: event);
      expect(text.body, isNot('Server English body'), reason: event);
    }
  });

  test('COD cancelled/disputed bodies are dedicated exact strings', () {
    SupplierNotification notice(String event) => SupplierNotification(
          id: _noticeId,
          title: 'Server English title',
          body: 'Server English body',
          deepLink: '/supplier/orders/$_orderId',
          payload: {'eventType': event},
          createdAt: DateTime.utc(2026),
        );
    const expected = {
      SplyzoLanguage.english: (
        'Order cancelled. Do not collect cash for this order.',
        'Cash collection is disputed. Check Payment and bills before collecting again.',
      ),
      SplyzoLanguage.hindi: (
        'ऑर्डर रद्द हो गया है। इस ऑर्डर के लिए कैश न लें।',
        'कैश लेने पर विवाद है। फिर कैश लेने से पहले पेमेंट और बिल देखें।',
      ),
      SplyzoLanguage.hinglish: (
        'Order cancel ho gaya hai. Is order ke liye cash mat lo.',
        'Cash lene par vivaad hai. Dobara cash lene se pehle Payment aur bill dekho.',
      ),
    };
    for (final entry in expected.entries) {
      final strings = SplyzoStrings(entry.key);
      expect(
          supplierNotificationText(
                  notice('COD_CHILD_CANCELLATION_OBLIGATION'), strings)
              .body,
          entry.value.$1,
          reason: '${entry.key.code} cancelled');
      expect(
          supplierNotificationText(notice('COD_COLLECTION_DISPUTED'), strings)
              .body,
          entry.value.$2,
          reason: '${entry.key.code} disputed');
      // Dedicated strings, not the generic updates fallback.
      expect(entry.value.$1, isNot(strings.updatesHere));
      expect(entry.value.$2, isNot(strings.updatesHere));
    }
  });

  test('order DTO parses acceptBy, window, contact, canReject', () {
    final order = SupplierOrder.parse({
      'id': _orderId,
      'purchaseOrderId': _noticeId,
      'status': 'PENDING_ACCEPTANCE',
      'totalPaise': '10000',
      'createdAt': '2026-12-28T04:00:00.000Z',
      'placedAt': '2026-12-28T04:00:00.000Z',
      'acceptBy': '2026-12-28T06:00:00.000Z',
      'deliveryWindow': {
        'deliveryFrom': '2026-12-29T04:30:00.000Z',
        'deliveryUntil': '2026-12-29T06:30:00.000Z',
      },
      'customerContact': {'name': 'Customer One', 'phone': '+919876543210'},
      'canAccept': true,
      'canReject': true,
      'canRejectUnpaid': false,
      'items': [
        {
          'id': _noticeId,
          'sku': 'CEM-1',
          'name': 'Cement',
          'quantity': '1',
          'unitCode': 'BAG',
        }
      ],
    });
    expect(order.acceptBy, DateTime.utc(2026, 12, 28, 6));
    expect(order.customerContact?.phone, '+919876543210');
    expect(order.canReject, isTrue);
    expect(order.deliveryFrom, DateTime.utc(2026, 12, 29, 4, 30));
  });

  testWidgets('inbox shows localised alert, tap marks read and opens orders',
      (tester) async {
    final seen = <http.Request>[];
    final api = _api(seen);
    addTearDown(api.close);
    SupplierDeepLinkTarget? opened;
    String? openedId;
    await tester.pumpWidget(MaterialApp(
      home: SplyzoLanguageScope(
        language: SplyzoLanguage.hinglish,
        child: SupplierNotificationsView(
          repository: SupplierNotificationsRepository(api),
          onOpenTarget: (target, id) {
            opened = target;
            openedId = id;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Naya order! Jaldi accept karo.'), findsOneWidget);
    await tester.tap(find.text('Naya order! Jaldi accept karo.'));
    await tester.pumpAndSettle();
    expect(opened, SupplierDeepLinkTarget.orders);
    expect(openedId, _orderId);
    expect(seen.any((r) => r.method == 'POST' && r.url.path.endsWith('/read')),
        isTrue);
  });

  testWidgets('bell badge shows unread count from polling endpoint',
      (tester) async {
    final seen = <http.Request>[];
    final api = _api(seen);
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
      home: SplyzoLanguageScope(
        language: SplyzoLanguage.english,
        child: Scaffold(
          body: SupplierNotificationBell(
            repository: SupplierNotificationsRepository(api),
            onPressed: () {},
            pollInterval: const Duration(hours: 1),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.byTooltip('Notifications: 1'), findsOneWidget);
  });

  test('unreadCount poll asks for one row only', () async {
    final seen = <http.Request>[];
    final api = _api(seen);
    addTearDown(api.close);
    final count = await SupplierNotificationsRepository(api).unreadCount();
    expect(count, 1);
    expect(seen, hasLength(1));
    expect(seen.single.url.queryParameters['limit'], '1');
  });
}
