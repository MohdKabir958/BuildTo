import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:customer_app/v21/customer_api.dart';
import 'package:splyzo_ui/splyzo_ui.dart';
import 'customer_fixture.dart';

void main() {
  test('exact money, unit quantities and empty envelopes', () {
    expect(money('123456789012345'), '₹12,34,56,78,90,123.45');
    expect(price('390.50', const SplyzoStrings(SplyzoLanguage.english)),
        '₹390.50');
    expect(price('1.2345', const SplyzoStrings(SplyzoLanguage.english)),
        '₹1.2345');
    expect(
      estimatedLinePaise({'unitPrice': '1.2345', 'quantity': '10.125'}),
      BigInt.from(1250),
    );
    expect(decimal(scaled('10.125', 3), 3), '10.125');
    expect(quantityStep('10', '10', '0.125', null, 1), '10.125');
    expect(quantityStep('10', '10', '5', null, -1), '10');
    expect(quantityStep('10', '10', '5', '12', 1), '10');
    expect(rows(null), isEmpty);
    expect(rows({'items': []}), isEmpty);
    expect(() => scaled('1e3', 3), throwsFormatException);
  });
  test('zero or invalid price is never a bare rupee zero', () {
    const en = SplyzoStrings(SplyzoLanguage.english);
    const hi = SplyzoStrings(SplyzoLanguage.hindi);
    expect(price('0', en), 'Price unavailable');
    expect(price(0, en), 'Price unavailable');
    expect(price(null, en), 'Price unavailable');
    expect(price('not-a-price', en), 'Price unavailable');
    expect(price('-5', en), 'Price unavailable');
    expect(price('0', hi), isNot('Price unavailable'));
    expect(price('0', hi), contains(RegExp(r'[\u0900-\u097F]')));
    expect(hasUsablePrice('0'), isFalse);
    expect(hasUsablePrice('0.01'), isTrue);
    expect(hasUsablePrice(null), isFalse);
  });
  test('origin and image boundaries reject credential leakage', () {
    for (final s in [
      'http://example.com',
      'https://user:pass@example.com',
      'https://example.com/api',
      'https://example.com?x=1',
      'https://example.com#x',
    ]) {
      expect(() => CustomerApi.parseOrigin(s), throwsA(isA<CustomerProblem>()));
    }
    final f = CustomerFixture();
    addTearDown(f.dispose);
    expect(f.api.imageUri('https://evil.test/api/v2/catalog/images/a'), isNull);
    expect(f.api.imageUri('//evil.test/a'), isNull);
    expect(f.api.imageUri('/api/v2/media/a'), isNull);
    expect(f.api.imageUri('/api/v2/catalog/images/a')!.host, 'api.splyzo.test');
  });
  test(
    'public requests omit credentials and cart mutations preserve exact contract',
    () async {
      final f = CustomerFixture();
      addTearDown(f.dispose);
      await f.api.categories();
      expect(f.requests.last.headers['authorization'], isNull);
      await f.api.setLine(id(12), '10.125', 3, addressId: id(99));
      expect(f.requests.last.headers['authorization'], 'Bearer fixture-token');
      expect(jsonDecode(f.requests.last.body), {
        'quantity': '10.125',
        'expectedVersion': 3,
        'addressId': id(99),
      });
      expect(f.version, 4);
      await expectLater(
        f.api.setLine(id(12), '10', 3, addressId: id(99)),
        throwsA(
          isA<CustomerProblem>().having(
            (e) => e.code,
            'code',
            'CART_VERSION_CONFLICT',
          ),
        ),
      );
    },
  );
  test('Batch8 page shape: truncated flags and allPages cursor walk', () async {
    // Capped list: truncated with no cursor must not read as complete.
    final capped = page({
      'items': [
        {'id': id(1)}
      ],
      'nextCursor': null,
      'hasMore': true,
      'truncated': true,
    });
    expect(capped.truncated, isTrue);
    expect(capped.nextCursor, isNull);
    expect(
      page({'items': [], 'nextCursor': null, 'hasMore': false}).truncated,
      isFalse,
    );
    expect(
      () => page({'items': [], 'nextCursor': null, 'truncated': 'yes'}),
      throwsA(isA<CustomerProblem>()),
    );
    CustomerApi apiWith(Object? Function(http.Request) respond) => CustomerApi(
          origin: Uri.parse('https://api.splyzo.test'),
          token: () async => 'fixture-token',
          client: MockClient((request) async => http.Response(
                jsonEncode({'data': respond(request)}),
                200,
              )),
        );
    final walked = apiWith((request) {
      final cursor = request.url.queryParameters['cursor'];
      return cursor == null
          ? {
              'items': [
                {'id': id(1)}
              ],
              'nextCursor': id(1),
              'hasMore': true,
              'truncated': true,
            }
          : {
              'items': [
                {'id': id(2)}
              ],
              'nextCursor': null,
              'hasMore': false,
              'truncated': false,
            };
    });
    addTearDown(walked.close);
    expect(
      (await walked.allPages('/api/v2/me/addresses')).map((row) => row['id']),
      [id(1), id(2)],
    );
    final cappedApi = apiWith((_) => {
          'items': [
            {'id': id(1)}
          ],
          'nextCursor': null,
          'hasMore': true,
          'truncated': true,
        });
    addTearDown(cappedApi.close);
    await expectLater(
      cappedApi.allPages('/api/v2/me/addresses'),
      throwsA(isA<CustomerProblem>()),
    );
  });
  test('daily deal checkout sends exact selected ids', () async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await f.api.preview(id(7), 3, 'deal-preview-key', dailyDealIds: [id(99)]);
    expect(jsonDecode(f.requests.last.body), {
      'addressId': id(7),
      'expectedCartVersion': 3,
      'dailyDealIds': [id(99)],
    });
  });
  test('placement sends exactly accepted delivery confirmation ids', () async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await f.api.place(id(15), 'confirmed-placement',
        deliveryConfirmationIds: [id(90), id(91)]);
    expect(jsonDecode(f.requests.last.body), {
      'clientRequestId': 'confirmed-placement',
      'deliveryConfirmationIds': [id(90), id(91)],
    });
  });
  test('checkout and placement retain supplied idempotency keys', () async {
    final f = CustomerFixture();
    addTearDown(f.dispose);
    await f.api.preview(id(7), 3, 'preview-key');
    expect(f.requests.last.headers['idempotency-key'], 'preview-key');
    expect(jsonDecode(f.requests.last.body), {
      'addressId': id(7),
      'expectedCartVersion': 3,
    });
    await f.api.place(id(15), 'placement-key');
    expect(f.requests.last.headers['idempotency-key'], 'placement-key');
    expect(jsonDecode(f.requests.last.body), {
      'clientRequestId': 'placement-key',
    });
  });
  test(
    '401 invalidates private scope and never returns raw error details',
    () async {
      var reset = 0;
      final api = CustomerApi(
        origin: Uri.parse('https://api.splyzo.test'),
        token: () async => 'token',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {'code': 'INVALID_SESSION', 'message': 'secret details'},
            }),
            401,
          ),
        ),
      )..onUnauthorized = () => reset++;
      addTearDown(api.close);
      await expectLater(
        api.cart(),
        throwsA(
          isA<CustomerProblem>().having(
            (e) => e.message,
            'message',
            isNot(contains('secret')),
          ),
        ),
      );
      expect(reset, 1);
    },
  );
  test('payment and account errors do not expose provider details', () async {
    final api = CustomerApi(
      origin: Uri.parse('https://api.splyzo.test'),
      token: () async => 'token',
      client: MockClient(
        (_) async => http.Response(
          '{"error":{"code":"PROVIDER_ERROR","message":"internal provider text"}}',
          409,
        ),
      ),
    );
    addTearDown(api.close);
    await expectLater(
      api.call('/api/v2/orders/${id(9)}/payments', method: 'POST'),
      throwsA(
        isA<CustomerProblem>()
            .having((e) => e.code, 'code', 'PROVIDER_ERROR')
            .having((e) => e.message, 'message', contains('Check your order')),
      ),
    );
    await expectLater(
      api.me(),
      throwsA(
        isA<CustomerProblem>().having(
          (e) => e.message,
          'message',
          isNot(contains('internal provider')),
        ),
      ),
    );
  });

  test('an expired token retries the exact cart write once', () async {
    final requests = <http.Request>[];
    final api = CustomerApi(
      origin: Uri.parse('https://api.splyzo.test'),
      token: () async => 'expired',
      refreshToken: () async => 'refreshed',
      client: MockClient((request) async {
        requests.add(request);
        return requests.length == 1
            ? http.Response('{"error":{"code":"INVALID_SESSION"}}', 401)
            : http.Response('{"data":{"version":4,"items":[]}}', 200);
      }),
    )..onUnauthorized = () => fail('A recovered session must stay signed in');
    addTearDown(api.close);
    expect(
        (await api.setLine(id(12), '10', 3, addressId: id(99)))['version'], 4);
    expect(requests, hasLength(2));
    expect(requests.last.body, requests.first.body);
    expect(requests.last.url, requests.first.url);
    expect(requests.last.headers['authorization'], 'Bearer refreshed');
  });

  test('late responses from an old account are discarded', () async {
    final response = Completer<http.Response>();
    final api = CustomerApi(
      origin: Uri.parse('https://api.splyzo.test'),
      token: () async => 'token',
      client: MockClient((_) => response.future),
    );
    addTearDown(api.close);
    final future = api.cart();
    await Future<void>.delayed(Duration.zero);
    api.invalidate();
    response.complete(http.Response('{"data":{"items":[],"version":99}}', 200));
    await expectLater(future, throwsA(isA<CustomerProblem>()));
  });
}
