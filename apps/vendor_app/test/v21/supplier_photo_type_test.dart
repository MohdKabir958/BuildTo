import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vendor_app/v21/api/supplier_v21_api.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_repository.dart';
import 'package:vendor_app/v21/catalog/supplier_photo_type.dart';

Uint8List bytes(List<int> head, [int total = 16]) =>
    Uint8List.fromList([...head, ...List.filled(total - head.length, 0)]);

Uint8List isoBrand(String brand, {String box = 'ftyp'}) => Uint8List.fromList(
    [0, 0, 0, 16, ...box.codeUnits, ...brand.codeUnits, 0, 0, 0, 0]);

void main() {
  group('shared product photo detector (backend-exact)', () {
    final cases = <(String, Uint8List, String?)>[
      ('jpeg', bytes([0xff, 0xd8, 0xff]), 'image/jpeg'),
      ('jpeg short', bytes([0xff, 0xd8], 2), null),
      (
        'png full signature',
        bytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
        'image/png'
      ),
      ('png truncated signature', bytes([0x89, 0x50, 0x4e, 0x47], 4), null),
      (
        'png wrong last signature byte',
        bytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0b]),
        null
      ),
      (
        'webp',
        Uint8List.fromList(
            [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]),
        'image/webp'
      ),
      (
        'riff not webp',
        Uint8List.fromList(
            [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WAVE'.codeUnits]),
        null
      ),
      ('gif87a', bytes('GIF87a'.codeUnits), 'image/gif'),
      ('gif89a', bytes('GIF89a'.codeUnits), 'image/gif'),
      ('gif88a rejected', bytes('GIF88a'.codeUnits), null),
      ('gif prefix only rejected', bytes('GIF'.codeUnits), null),
      ('lowercase gif rejected', bytes('gif89a'.codeUnits), null),
      ('bmp', bytes([0x42, 0x4d]), 'image/bmp'),
      ('avif', isoBrand('avif'), 'image/avif'),
      ('avis', isoBrand('avis'), 'image/avif'),
      ('heic', isoBrand('heic'), 'image/heic'),
      ('heix', isoBrand('heix'), 'image/heic'),
      ('hevc', isoBrand('hevc'), 'image/heic'),
      ('hevx', isoBrand('hevx'), 'image/heic'),
      ('heim', isoBrand('heim'), 'image/heic'),
      ('heis', isoBrand('heis'), 'image/heic'),
      ('heif', isoBrand('heif'), 'image/heif'),
      ('mif1', isoBrand('mif1'), 'image/heif'),
      ('msf1', isoBrand('msf1'), 'image/heif'),
      // Brands are case-sensitive: uppercase is not a known brand.
      ('HEIC uppercase rejected', isoBrand('HEIC'), null),
      ('AVIF uppercase rejected', isoBrand('AVIF'), null),
      ('Heic mixed case rejected', isoBrand('Heic'), null),
      ('unknown brand rejected', isoBrand('mp42'), null),
      ('uppercase FTYP box rejected', isoBrand('heic', box: 'FTYP'), null),
      ('unknown bytes', bytes([1, 2, 3, 4, 5, 6, 7, 8]), null),
      ('empty', Uint8List(0), null),
      ('script bytes', bytes('<script>'.codeUnits), null),
    ];
    for (final (name, input, expected) in cases) {
      test(name, () => expect(supplierDetectPhotoType(input), expected));
    }
  });

  group('uploadProductPhoto allowlist', () {
    const supplier = '123e4567-e89b-12d3-a456-426614174000';
    final png = bytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
    SupplierCatalogRepository repo(List<http.Request> seen) =>
        SupplierCatalogRepository(SupplierV21Api(
          origin: Uri.parse('https://example.com'),
          token: () async => 'fixture-token',
          httpClient: MockClient((request) async {
            seen.add(request);
            return http.Response(
                jsonEncode({
                  'data': {'imageUrl': '/api/v2/catalog/images/$supplier'}
                }),
                201);
          }),
        ));

    test('matching detected type uploads', () async {
      final seen = <http.Request>[];
      final url = await repo(seen).uploadProductPhoto(
          supplierId: supplier, bytes: png, contentType: 'image/png');
      expect(url, '/api/v2/catalog/images/$supplier');
      expect(seen.single.headers['Content-Type'], 'image/png');
    });

    test('declared type outside allowlist never uploads', () async {
      for (final bad in [
        'image/svg+xml',
        'image/jpg',
        'image/png; charset=utf-8',
        'IMAGE/PNG',
        'application/octet-stream',
        '',
      ]) {
        final seen = <http.Request>[];
        await expectLater(
            repo(seen).uploadProductPhoto(
                supplierId: supplier, bytes: png, contentType: bad),
            throwsFormatException,
            reason: bad);
        expect(seen, isEmpty, reason: bad);
      }
    });

    test('unknown or mismatched bytes never upload', () async {
      for (final (input, type) in [
        (bytes([1, 2, 3]), 'image/png'),
        (png, 'image/jpeg'),
        (isoBrand('HEIC'), 'image/heic'),
        (bytes('GIF88a'.codeUnits), 'image/gif'),
      ]) {
        final seen = <http.Request>[];
        await expectLater(
            repo(seen).uploadProductPhoto(
                supplierId: supplier, bytes: input, contentType: type),
            throwsFormatException,
            reason: type);
        expect(seen, isEmpty, reason: type);
      }
    });

    test('heic/heif family declaration matches backend rule', () async {
      final seen = <http.Request>[];
      await repo(seen).uploadProductPhoto(
          supplierId: supplier,
          bytes: isoBrand('heic'),
          contentType: 'image/heif');
      expect(seen, hasLength(1));
    });
  });
}
