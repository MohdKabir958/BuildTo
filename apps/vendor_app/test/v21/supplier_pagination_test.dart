import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/api/supplier_v21_models.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';

void main() {
  group('Batch 8 supplier page parser', () {
    test('capped truncated page with null cursor is not complete', () {
      final page = supplierPageItems({
        'items': [
          {'id': 'a'}
        ],
        'nextCursor': null,
        'hasMore': true,
        'truncated': true,
      });
      expect(page.items, hasLength(1));
      expect(page.truncated, isTrue);
      expect(page.nextCursor, isNull);
    });

    test('complete page and legacy bare array are not truncated', () {
      expect(
        supplierPageItems({
          'items': <Object>[],
          'nextCursor': null,
          'hasMore': false,
          'truncated': false,
        }).truncated,
        isFalse,
      );
      expect(supplierPageItems(<Object>[]).truncated, isFalse);
      // Bare-array cap boundary: 99 rows can be complete, exactly 100
      // cannot prove there is no 101st row, so it is truncated.
      expect(supplierPageItems(List.generate(99, (i) => i)).truncated, isFalse);
      expect(supplierPageItems(List.generate(100, (i) => i)).truncated, isTrue);
      expect(supplierPageItems(List.generate(101, (i) => i)).truncated, isTrue);
      expect(
        supplierPageItems({
          'items': <Object>[],
          'nextCursor': 'next',
        }).truncated,
        isTrue,
      );
    });

    test('malformed page metadata fails closed', () {
      for (final bad in [
        {'nextCursor': null},
        {'items': <Object>[]},
        {'items': <Object>[], 'nextCursor': ''},
        {'items': <Object>[], 'nextCursor': null, 'truncated': 'yes'},
        {'items': <Object>[], 'nextCursor': null, 'hasMore': 1},
        'not-a-page',
      ]) {
        expect(() => supplierPageItems(bad), throwsFormatException);
      }
    });

    test('duplicate identities still fail through the page list parser', () {
      expect(
        () => catalogPageList(
          {
            'items': [
              {'id': 'same'},
              {'id': 'same'},
            ],
            'nextCursor': null,
            'hasMore': false,
            'truncated': false,
          },
          (raw) => catalogObject(raw)['id'] as String,
          (id) => id,
        ),
        throwsFormatException,
      );
    });

    test('allPages follows cursors and concatenates every row', () async {
      final cursors = <String?>[];
      final rows = await supplierAllPages<String>(
        (cursor) async {
          cursors.add(cursor);
          return cursor == null
              ? {
                  'items': ['first'],
                  'nextCursor': 'cursor-1',
                  'hasMore': true,
                  'truncated': true,
                }
              : {
                  'items': ['second'],
                  'nextCursor': null,
                  'hasMore': false,
                  'truncated': false,
                };
        },
        (data) => catalogPageList(data, (raw) => raw as String, (id) => id),
      );
      expect(rows, ['first', 'second']);
      expect(cursors, [null, 'cursor-1']);
    });

    test('allPages refuses capped or repeated-cursor partial lists', () async {
      await expectLater(
        supplierAllPages<String>(
          (_) async => {
            'items': ['only'],
            'nextCursor': null,
            'hasMore': true,
            'truncated': true,
          },
          (data) => catalogPageList(data, (raw) => raw as String, (id) => id),
        ),
        throwsFormatException,
      );
      await expectLater(
        supplierAllPages<String>(
          (_) async => {
            'items': ['loop'],
            'nextCursor': 'same',
            'hasMore': true,
            'truncated': true,
          },
          (data) => catalogPageList(data, (raw) => raw as String, (id) => id),
        ),
        throwsFormatException,
      );
    });

    test('allPages duplicate identity across pages fails', () async {
      await expectLater(
        supplierAllPages<String>(
          (cursor) async => cursor == null
              ? {
                  'items': ['same'],
                  'nextCursor': 'cursor-1',
                  'hasMore': true,
                  'truncated': true,
                }
              : {
                  'items': ['same'],
                  'nextCursor': null,
                  'hasMore': false,
                  'truncated': false,
                },
          (data) => catalogPageList(data, (raw) => raw as String, (id) => id),
          idOf: (id) => id,
        ),
        throwsFormatException,
      );
    });

    test('catalogList never silently drops truncation', () {
      String id(Object? raw) => raw as String;
      expect(catalogList(['a', 'b'], id, id), ['a', 'b']);
      // Capped page object: truncation must fail loudly, not vanish.
      expect(
          () => catalogList({
                'items': ['a'],
                'nextCursor': null,
                'hasMore': true,
                'truncated': true,
              }, id, id),
          throwsFormatException);
      // Cursor page likewise.
      expect(
          () => catalogList({
                'items': ['a'],
                'nextCursor': 'next'
              }, id, id),
          throwsFormatException);
      // Bare array at the 100 cap likewise.
      expect(() => catalogList(List.generate(100, (i) => 'row-$i'), id, id),
          throwsFormatException);
      expect(catalogList(List.generate(99, (i) => 'row-$i'), id, id),
          hasLength(99));
    });

    test('identity parses suppliers truncation strictly', () {
      final identity = SupplierV21Identity.fromJson({
        'id': 'user-1',
        'displayName': 'Supplier Tester',
        'suppliers': <Object>[],
        'suppliersNextCursor': 'cursor-1',
        'suppliersTruncated': true,
      });
      expect(identity.suppliersTruncated, isTrue);
      expect(identity.suppliersNextCursor, 'cursor-1');
      expect(
        () => SupplierV21Identity.fromJson({
          'id': 'user-1',
          'displayName': 'Supplier Tester',
          'suppliers': <Object>[],
          'suppliersTruncated': 'yes',
        }),
        throwsFormatException,
      );
    });
  });
}
