import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kraveo_ui/kraveo_ui.dart' show ClerkIdentity;
import 'package:customer_app/v21/customer_api.dart';
import 'package:customer_app/v21/customer_session.dart';

String id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

/// Batch 8 cursor-page envelope for list endpoints.
Map<String, dynamic> paged(Object? items) => {
      'items': items,
      'nextCursor': null,
      'hasMore': false,
      'truncated': false,
    };

class FixtureIdentity implements CustomerIdentity {
  @override
  final ValueNotifier<ClerkIdentity> identity = ValueNotifier(
    ClerkIdentity(
      ready: true,
      signedIn: true,
      userId: id(1),
      sessionId: 'session_fixture',
    ),
  );
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> authenticate({String mode = 'signInOrUp'}) async {
    identity.value = ClerkIdentity(
      ready: true,
      signedIn: true,
      userId: id(1),
      sessionId: 'session_fixture',
    );
    return true;
  }

  @override
  Future<String?> token({bool forceRefresh = false}) async =>
      identity.value.signedIn ? 'fixture-token' : null;
  @override
  Future<bool> signOut() async {
    identity.value = const ClerkIdentity(ready: true, signedIn: false);
    return true;
  }
}

class CustomerFixture {
  final requests = <http.Request>[];
  final bool commissionBlocked;
  int version = 3;
  bool failCategories = false, failProducts = false;
  bool freightUnavailable = false, paymentHistoryUnavailable = false;
  List<Data> paymentAttempts = [],
      orderRefunds = [],
      orderReturns = [],
      orderInvoices = [];
  List<Data> supportCases = [], notifications = [];
  int unreadCount = 0;
  bool reorderConflictOnce = false;
  String? supportPreviousCursor;

  List<Data> projects = [], sites = [], suggestions = [];
  final policies = <String, Data>{};
  bool paginateWorkspace = false, failSuggestions = false;
  bool exactCatalog = true, multipleOffers = false, multipleOptions = false;
  bool availabilitySupported = false, offerCanAdd = true;
  bool featuredSupported = false,
      bestSellingSupported = false,
      dealsSupported = false;
  List<Data> featured = [], bestSelling = [], similar = [], dailyDeals = [];
  List<Data> categories = [
    {'id': id(3), 'name': 'Cement & concrete', 'popularOrder': 2},
    {'id': id(5), 'name': 'Steel & TMT', 'popularOrder': 1},
    {'id': id(13), 'name': 'Bricks & blocks'},
  ];
  List<Data> cartItems = [];
  List<Data> shipments = [];
  Data? shipmentSupportCase;
  Data? rfq;
  final auth = FixtureIdentity();
  late final CustomerApi api;
  late final CustomerSession session;
  final products = <Data>[
    {
      'id': id(2),
      'code': 'cement-opc',
      'name': 'UltraTech Cement 50 kg',
      'category': {'id': id(3), 'name': 'Cement & concrete'},
      'fromPrice': '390.00',
      'fromUnit': 'BAG',
      'description': 'OPC 43 grade cement for your next project.',
      'specification': {'grade': 'OPC 43', 'pack': '50 kg'},
      'images': [
        {'id': id(30), 'position': 0}
      ],
      'imageUrl': '/api/v2/catalog/images/${id(30)}',
      'hasApprovedPhoto': true,
    },
    {
      'id': id(4),
      'name': 'TMT steel bars 12 mm',
      'category': {'id': id(5), 'name': 'Steel & TMT'},
      'fromPrice': '82.00',
      'fromUnit': 'KG',
      'images': [
        {'id': id(31), 'position': 0}
      ],
      'imageUrl': '/api/v2/catalog/images/${id(31)}',
      'hasApprovedPhoto': true,
    },
  ];
  late final address = <String, dynamic>{
    'id': id(7),
    'cityId': id(8),
    'cityName': 'Hyderabad',
    'stateCode': 'TS',
    'label': 'New home site',
    'recipientName': 'Kabir',
    'phoneE164': '+919876543210',
    'line1': 'Plot 24, Jubilee Hills',
    'locality': 'Jubilee Hills',
    'postalCode': '500033',
    'isDefault': true,
  };
  late final order = <String, dynamic>{
    'id': id(9),
    'publicNumber': 'SP-2026-1042',
    'status': 'PLACED',
    'paymentStatus': 'PENDING',
    'totalPaise': '395000',
    'subtotalPaise': '390000',
    'taxPaise': '0',
    'deliveryPaise': '5000',
    'discountPaise': '0',
    'placedAt': '2026-11-13T10:00:00Z',
    'addressSnapshot': address,
    'suppliers': [
      {
        'id': id(10),
        'supplierId': id(6),
        'status': 'PENDING',
        'codStatus': 'DUE',
        'codCollectionDuePaise': '395000',
        'codObligationAmountPaise': '395000',
        'codRecorded': false,
        'codVerified': false,
        'totalPaise': '395000',
        'items': [
          {
            'id': id(11),
            'listingId': id(12),
            'name': 'UltraTech Cement 50 kg',
            'unitCode': 'BAG',
            'quantity': '10',
            'unitPrice': '390.00',
            'lineTotalPaise': '390000',
          },
        ],
      },
    ],
  };
  CustomerFixture({
    String origin = 'https://api.splyzo.test',
    this.commissionBlocked = false,
  }) {
    api = CustomerApi(
      origin: Uri.parse(origin),
      token: auth.token,
      client: MockClient(handle),
    );
    session = CustomerSession(api: api, auth: auth)
      ..user = {'id': id(1), 'displayName': 'Kabir'};
  }
  Future<http.Response> handle(http.Request r) async {
    requests.add(r);
    dynamic data;
    final path = r.url.path;
    final body =
        r.body.isEmpty ? <String, dynamic>{} : object(jsonDecode(r.body));
    if (path == '/api/v2/system') {
      data = {
        'apiVersion': 'v2',
        'capabilities': [
          if (exactCatalog) 'catalog.exact-product-detail',
          if (availabilitySupported) 'catalog.offer-availability',
          if (dealsSupported) 'home.daily-deals',
          if (featuredSupported) 'home.featured',
          if (bestSellingSupported) 'home.best-selling',
        ],
      };
    } else if (path == '/api/v2/catalog/products/${id(2)}' ||
        path == '/api/v2/catalog/products/${id(22)}') {
      final small = path.endsWith(id(22));
      data = {
        ...products.first,
        'id': small ? id(22) : id(2),
        'name': small ? 'UltraTech Cement 25 kg' : products.first['name'],
        'optionLabel': small ? '25 kg' : '50 kg',
        'netWeightKg': small ? '25' : '50',
        'images': [
          {'id': id(24), 'position': 0},
          {'id': id(25), 'position': 1},
        ],
        'attributeDefinitions': [
          {'key': 'grade', 'label': 'Cement grade'},
        ],
      };
    } else if (path.endsWith('/similar')) {
      data = {'items': similar, 'nextCursor': null};
    } else if (path.endsWith('/options')) {
      data = {
        'items': [
          {...products.first, 'optionLabel': '50 kg'},
          if (multipleOptions)
            {
              ...products.first,
              'id': id(22),
              'name': 'UltraTech Cement 25 kg',
              'optionLabel': '25 kg',
            },
        ],
        'nextCursor': null,
      };
    } else if (path.endsWith('/offers')) {
      final small = path.contains(id(22));
      data = {
        'items': [
          {
            'id': small ? id(23) : id(12),
            'supplierId': id(6),
            'supplierName': 'Shree Shyam Enterprises',
            'productId': small ? id(22) : id(2),
            'unitCode': 'BAG',
            'unitPrice': small ? '210.00' : '390.00',
            'packSize': '1',
            'minOrderQty': '10',
            'stepQty': '5',
            'maxOrderQty': '1000',
            'taxInclusive': true,
            'priceTiers': [],
          },
          if (multipleOffers)
            {
              'id': id(26),
              'supplierId': id(14),
              'supplierName': 'ABC Building Materials',
              'productId': small ? id(22) : id(2),
              'unitCode': 'BAG',
              'unitPrice': small ? '215.00' : '395.00',
              'packSize': '1',
              'minOrderQty': '5',
              'stepQty': '5',
              'maxOrderQty': '1000',
              'taxInclusive': true,
              'priceTiers': [],
            },
        ],
        'nextCursor': null,
      };
    } else if (path.endsWith('/areas')) {
      data = [
        {'id': id(80), 'name': 'Jubilee Hills'}
      ];
    } else if (path == '/api/v2/me/home/deals') {
      data = {'items': dailyDeals, 'nextCursor': null};
    } else if (path == '/api/v2/me/home/featured') {
      data = {'items': featured, 'nextCursor': null};
    } else if (path == '/api/v2/me/home/best-selling') {
      data = {'items': bestSelling, 'nextCursor': null, 'windowDays': 30};
    } else if (path.endsWith('/availability')) {
      data = {
        'listingId': path.split('/')[5],
        'quantity': r.url.queryParameters['quantity'],
        'stockStatus': offerCanAdd ? 'SUFFICIENT' : 'OUT_OF_STOCK',
        'storeStatus': 'OPEN',
        'serviceability': 'SERVICEABLE',
        'deliveryMode': 'FLAT',
        'eta': null,
        'canAdd': offerCanAdd,
      };
    } else if (path == '/api/v2/me') {
      data = {'id': id(1), 'displayName': 'Kabir'};
    } else if (path == '/api/v2/catalog/categories') {
      if (failCategories) {
        return http.Response('{"error":{"message":"Try again"}}', 503);
      }
      data = paged(categories);
    } else if (path == '/api/v2/catalog/products' ||
        path == '/api/v2/me/catalog/products') {
      if (failProducts) {
        return http.Response(
            '{"error":{"message":"Product service unavailable"}}', 503);
      }
      data = {'items': products, 'nextCursor': null};
    } else if (path == '/api/v2/me/catalog/nearby-suppliers') {
      data = {
        'items': r.url.queryParameters['addressId'] == address['id']
            ? [
                {
                  'id': id(6),
                  'displayName': 'Shree Shyam Enterprises',
                  'serviceability': 'SERVICEABLE',
                  'storeStatus': 'OPEN',
                  'stockStatus': 'SUFFICIENT',
                  'deliveryMode': 'FLAT',
                  'distanceKm': null,
                  'eta': null,
                },
              ]
            : [],
        'nextCursor': null,
      };
    } else if (path == '/api/v2/catalog/suppliers') {
      data = {
        'items': [
          {'id': id(6), 'displayName': 'Shree Shyam Enterprises'},
          {'id': id(14), 'displayName': 'ABC Building Materials'},
        ],
        'nextCursor': null,
      };
    } else if (path == '/api/v2/catalog/listings') {
      data = paged([
        {
          'id': id(12),
          'supplierId': id(6),
          'supplierName': 'Shree Shyam Enterprises',
          'productId': id(2),
          'unitCode': 'BAG',
          'unitPrice': '390.00',
          'minOrderQty': '10',
          'stepQty': '5',
          'maxOrderQty': '1000',
          'taxInclusive': true,
          'priceTiers': [],
        },
      ]);
    } else if (path == '/api/v2/cart') {
      data = {'version': version, 'items': cartItems};
    } else if (path.startsWith('/api/v2/cart/lines/')) {
      if (body['expectedVersion'] != version) {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'CART_VERSION_CONFLICT',
              'message': 'Refresh cart.',
            },
          }),
          409,
        );
      }
      version++;
      final listingId = path.split('/').last;
      cartItems =
          cartItems.where((item) => item['listingId'] != listingId).toList();
      if (r.method != 'DELETE') {
        cartItems = [
          ...cartItems,
          {
            'listingId': listingId,
            'quantity': body['quantity'],
            'displayName': 'UltraTech Cement 50 kg',
            'supplierId': id(6),
            'supplierName': 'Shree Shyam Enterprises',
            'unitCode': 'BAG',
            'unitPrice': '390.00',
            'available': true,
            'minOrderQty': '10',
            'stepQty': '5',
            'maxOrderQty': '1000',
          },
        ];
      }
      data = {'version': version, 'items': cartItems};
    } else if (path == '/api/v2/me/addresses') {
      data = r.method == 'GET' ? paged([address]) : {...address, ...body};
    } else if (path == '/api/v2/delivery/cities') {
      data = paged([
        {'id': id(8), 'name': 'Hyderabad'},
      ]);
    } else if (path.startsWith('/api/v2/content/')) {
      final policy = policies[path.split('/').last];
      if (policy == null) {
        return http.Response('{"error":{"code":"NOT_FOUND"}}', 404);
      }
      data = policy;
    } else if (path == '/api/v2/me/product-suggestions') {
      if (failSuggestions) {
        return http.Response('{"error":{"code":"UNAVAILABLE"}}', 503);
      }
      data = {'items': suggestions, 'nextCursor': null};
    } else if (path == '/api/v2/me/sites' || path == '/api/v2/me/projects') {
      final isSite = path.endsWith('/sites');
      final records = isSite ? sites : projects;
      if (r.method == 'POST') {
        final item = <String, dynamic>{
          'id': id(isSite ? 94 : 93),
          if (isSite) ...{'active': true, 'addressAvailable': true} else
            'status': 'ACTIVE',
          ...body,
        };
        records.add(item);
        data = item;
      } else {
        final addressId = r.url.queryParameters['addressId'];
        final filtered = records
            .where((record) =>
                addressId == null ||
                (record['addressId'] == addressId &&
                    record['active'] == true &&
                    record['addressAvailable'] != false &&
                    (record['projectId'] == null ||
                        projects.any((p) =>
                            p['id'] == record['projectId'] &&
                            p['status'] == 'ACTIVE'))))
            .toList();
        final cursor = r.url.queryParameters['cursor'];
        final start = cursor == null
            ? 0
            : filtered.indexWhere((p) => p['id'] == cursor) + 1;
        final items = paginateWorkspace
            ? filtered.skip(start).take(1).toList()
            : filtered;
        data = {
          'items': items,
          'nextCursor':
              paginateWorkspace && start + items.length < filtered.length
                  ? items.last['id']
                  : null
        };
      }
    } else if (path.startsWith('/api/v2/me/sites/') ||
        path.startsWith('/api/v2/me/projects/')) {
      final isSite = path.startsWith('/api/v2/me/sites/');
      final records = isSite ? sites : projects;
      final record = records.firstWhere((p) => p['id'] == path.split('/').last);
      if (r.method == 'PATCH') {
        record.addAll(body);
        if (isSite && body.containsKey('addressId')) {
          record['addressAvailable'] = true;
        }
      } else if (r.method == 'DELETE') {
        if (isSite) {
          record['active'] = false;
        } else {
          record['status'] = 'ARCHIVED';
        }
      }
      data = record;
    } else if (path == '/api/v2/orders/${id(9)}/reorder') {
      if (reorderConflictOnce) {
        reorderConflictOnce = false;
        version++;
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'CART_VERSION_CONFLICT',
              'message': 'Refresh cart.',
            },
          }),
          409,
        );
      }
      if (body['expectedVersion'] != version) {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'CART_VERSION_CONFLICT',
              'message': 'Refresh cart.',
            },
          }),
          409,
        );
      }
      version++;
      cartItems = [
        {
          'listingId': id(12),
          'quantity': '10',
          'displayName': 'UltraTech Cement 50 kg',
          'supplierId': id(6),
          'supplierName': 'Shree Shyam Enterprises',
          'unitCode': 'BAG',
          'unitPrice': '390.00',
          'available': true,
          'minOrderQty': '10',
          'stepQty': '5',
          'maxOrderQty': '1000',
        },
      ];
      data = {'version': version, 'items': cartItems};
    } else if (path == '/api/v2/orders') {
      data = {
        'items': [order],
        'nextCursor': null
      };
    } else if (path == '/api/v2/orders/${id(9)}') {
      data = order;
    } else if (path == '/api/v2/checkouts') {
      if (freightUnavailable) {
        return http.Response(
          '{"error":{"code":"DELIVERY_UNAVAILABLE"}}',
          422,
        );
      }
      if (commissionBlocked) {
        return http.Response(
          '{"error":{"code":"COMMISSION_POLICY_NOT_CONFIGURED"}}',
          409,
        );
      }
      data = {
        'id': id(15),
        'status': 'OPEN',
        'totalPaise': '395000',
        'subtotalPaise': '390000',
        'taxPaise': '0',
        'deliveryPaise': '5000',
        'discountPaise': '0',
        'breakdown': {
          'deliveryConfirmationRequired': false,
          'suppliers': [
            {'supplierId': id(6)}
          ],
          'items': [],
        },
        'deliveryConfirmations': [],
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 10))
            .toUtc()
            .toIso8601String(),
      };
    } else if (path == '/api/v2/checkouts/${id(15)}') {
      data = {
        'id': id(15),
        'status': 'OPEN',
        'addressId': id(7),
        'totalPaise': '395000',
        'subtotalPaise': '390000',
        'taxPaise': '0',
        'deliveryPaise': '5000',
        'discountPaise': '0',
        'breakdown': {
          'deliveryConfirmationRequired': false,
          'suppliers': [
            {'supplierId': id(6)}
          ],
          'items': [],
        },
        'deliveryConfirmations': [],
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 10))
            .toUtc()
            .toIso8601String(),
      };
    } else if (path == '/api/v2/checkouts/${id(15)}/place') {
      data = order;
    } else if (path == '/api/v2/me/wishlist') {
      data = paged([]);
    } else if (path == '/api/v2/me/notifications') {
      data = {
        'items': notifications,
        'nextCursor': null,
        'unreadCount': unreadCount
      };
    } else if (path == '/api/v2/support/contact') {
      data = {
        'configured': true,
        'supportPhone': '+919876543210',
        'supportWhatsapp': '+919876543210',
      };
    } else if (path == '/api/v2/support/cases') {
      data = r.method == 'GET'
          ? {'items': supportCases, 'nextCursor': null}
          : {'id': id(16), 'subject': body['subject']};
    } else if (path == '/api/v2/support/cases/${id(16)}') {
      data = {
        'id': id(16),
        'subject': 'Order delivery question',
        'status': 'OPEN',
        'previousCursor': supportPreviousCursor,
        'messages': [
          {'authorId': id(1), 'body': 'Please confirm site delivery.'},
        ],
      };
    } else if (path.endsWith('/messages')) {
      data = {'id': id(17), 'body': body['message']};
    } else if (path == '/api/v2/rfqs') {
      if (r.method == 'POST') {
        rfq = {
          'id': id(18),
          'publicNumber': 'RFQ-104',
          'status': 'DRAFT',
          ...body,
        };
        data = rfq;
      } else {
        data = paged(rfq == null ? [] : [rfq]);
      }
    } else if (path == '/api/v2/rfqs/${id(18)}') {
      data = rfq;
    } else if (path.endsWith('/open')) {
      rfq!['status'] = 'OPEN';
      data = {'id': id(18), 'status': 'OPEN'};
    } else if (path.contains('/invitations/')) {
      data = {'alreadyInvited': false};
    } else if (path.endsWith('/shipments')) {
      data = shipments;
    } else if (shipmentSupportCase != null &&
        path == '/api/v2/support/cases/${shipmentSupportCase!['id']}') {
      data = shipmentSupportCase;
    } else if (path == '/api/v2/orders/${id(9)}/refunds') {
      data = {'items': orderRefunds, 'nextCursor': null};
    } else if (path == '/api/v2/orders/${id(9)}/returns') {
      data = paged(orderReturns);
    } else if (path == '/api/v2/orders/${id(9)}/invoices') {
      data = paged(orderInvoices);
    } else if (path == '/api/v2/orders/${id(9)}/payments') {
      if (paymentHistoryUnavailable) {
        return http.Response('{"error":{"code":"NOT_FOUND"}}', 404);
      }
      data = paymentAttempts;
    } else if (path.endsWith('/quotes') ||
        path.endsWith('/invoices') ||
        path.endsWith('/returns')) {
      data = paged([]);
    } else if (path.endsWith('/payments')) {
      data = [];
    } else {
      return http.Response(
        jsonEncode({
          'error': {
            'code': 'FIXTURE_ROUTE_MISSING',
            'message': 'Missing fixture route: $path',
          },
        }),
        404,
      );
    }
    return http.Response(
      jsonEncode({'data': data, 'requestId': 'fixture'}),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  void dispose() {
    session.dispose();
    auth.identity.dispose();
  }
}
