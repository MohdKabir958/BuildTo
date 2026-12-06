import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_models.dart';

void main() {
  const parent = CatalogCategory('root', 'Cement');
  const child = CatalogCategory('child', 'OPC', parentId: 'root');
  test('category labels show ancestry and tolerate a malformed cycle', () {
    expect(catalogCategoryLabel(child, [parent, child]), 'Cement / OPC');
    const a = CatalogCategory('a', 'A', parentId: 'b');
    const b = CatalogCategory('b', 'B', parentId: 'a');
    expect(catalogCategoryLabel(a, [a, b]), 'B / A');
  });
  test('physical options remain distinct and retain typed specification', () {
    const a = CatalogProduct(
        id: 'a',
        code: 'C25',
        name: 'Cement',
        categoryId: 'child',
        categoryName: 'OPC',
        netWeightKg: '25',
        specification: {'grade': 53});
    const b = CatalogProduct(
        id: 'b',
        code: 'C50',
        name: 'Cement',
        categoryId: 'child',
        categoryName: 'OPC',
        netWeightKg: '50');
    expect(a.exactLabel, contains('25 kg'));
    expect(b.exactLabel, contains('50 kg'));
    expect(a.exactLabel, isNot(b.exactLabel));
    expect(a.specification['grade'], 53);
  });
}
