import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/catalog/supplier_catalog_repository.dart';

void main() {
  const owner = '123e4567-e89b-12d3-a456-426614174000';
  const id = '123e4567-e89b-12d3-a456-426614174001';
  test('photo status is supplier scoped and immutable', () {
    final data = {
      'id': id,
      'uploadedBySupplierId': owner,
      'reviewStatus': 'DRAFT',
      'proposedProductId': null
    };
    expect(SupplierPhotoSubmission.parse(data, owner).productId, isNull);
    expect(
        () => SupplierPhotoSubmission.parse(data, id), throwsFormatException);
    expect(
        () => SupplierPhotoSubmission.parse(
            {...data, 'reviewStatus': 'UNKNOWN'}, owner),
        throwsFormatException);
  });
}
