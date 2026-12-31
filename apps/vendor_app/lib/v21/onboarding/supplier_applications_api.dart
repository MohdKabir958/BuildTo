import 'dart:convert';
import 'dart:typed_data';
import '../api/supplier_v21_api.dart';
import '../catalog/supplier_catalog_models.dart';
import 'supplier_application_models.dart';

/// Client for existing owner-only application APIs plus the S03 read-only
/// applicant detail route. All requests use the native Clerk token.
class SupplierApplicationsApi {
  const SupplierApplicationsApi(this.client);
  final SupplierV21Api client;

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );

  Future<String> uploadEvidence(Uint8List bytes, String mimeType) async {
    if (bytes.isEmpty ||
        bytes.length > 10 * 1024 * 1024 ||
        !{'application/pdf', 'image/png', 'image/jpeg'}.contains(mimeType)) {
      throw const FormatException('Choose a PDF, JPEG or PNG up to 10 MB.');
    }
    final response = await client.request(
      'POST',
      '/api/v2/media',
      body: {
        'purpose': 'EVIDENCE',
        'mimeType': mimeType,
        'base64': base64Encode(bytes),
      },
    );
    final id = response.requireObject()['id'];
    if (id is! String || !_uuid.hasMatch(id)) {
      throw const FormatException('Invalid uploaded document receipt');
    }
    return id;
  }

  Future<List<SupplierApplicationSummary>> list() async {
    final applications = await supplierAllPages(
      (cursor) async => (await client.get(
        '/api/v2/me/supplier-applications',
        query: cursor == null ? null : {'cursor': cursor},
      ))
          .data,
      (data) => catalogPageList(
        data,
        SupplierApplicationSummary.fromJson,
        (SupplierApplicationSummary item) => item.id,
        max: 50,
      ),
      idOf: (SupplierApplicationSummary item) => item.id,
    );
    if (applications.map((item) => item.id).toSet().length !=
        applications.length) {
      throw const FormatException('Invalid supplier application list');
    }
    return applications;
  }

  Future<SupplierApplicationDetail> detail(String supplierId) async {
    if (!_uuid.hasMatch(supplierId)) {
      throw const FormatException('Invalid supplier application ID');
    }
    final response = await client.get(
      '/api/v2/me/supplier-applications/$supplierId',
    );
    final result = SupplierApplicationDetail.fromJson(response.requireObject());
    if (result.summary.id != supplierId) {
      throw const FormatException('Supplier response scope mismatch');
    }
    return result;
  }

  Future<SupplierApplicationSummary> submit(
    SupplierRegistrationDraft draft,
  ) async {
    final response = await client.request(
      'POST',
      '/api/v2/supplier-applications',
      body: draft.toJson(),
    );
    final result = SupplierApplicationSummary.fromJson(
      response.requireObject(),
    );
    // Never trust a client side success message if the backend did not create
    // the expected pending application.
    if (result.approval != SupplierApplicationStatus.pending) {
      throw const FormatException('Unexpected supplier application transition');
    }
    return result;
  }

  Future<void> resubmit(
    String supplierId,
    String correctionNote, {
    Map<String, Object?> edits = const {},
  }) async {
    if (!_uuid.hasMatch(supplierId)) {
      throw const FormatException('Invalid supplier application ID');
    }
    final response = await client.request(
      'POST',
      '/api/v2/me/supplier-applications/$supplierId',
      body: {'correctionNote': correctionNote, ...edits},
    );
    final result = SupplierApplicationSummary.fromJson(
      response.requireObject(),
    );
    if (result.id != supplierId ||
        result.approval != SupplierApplicationStatus.pending) {
      throw const FormatException('Unexpected supplier application transition');
    }
  }

  /// This links a *previously provisioned*, privately owned media record.
  /// It does not upload a file, create a MediaAsset or expose the media key.
  Future<SupplierEvidenceReview> attachExistingEvidence({
    required String supplierId,
    required String mediaId,
    required SupplierEvidenceType type,
  }) async {
    if (!_uuid.hasMatch(supplierId) || !_uuid.hasMatch(mediaId)) {
      throw const FormatException('Invalid private evidence reference');
    }
    final response = await client.request(
      'POST',
      '/api/v2/supplier-applications/$supplierId/documents',
      body: {'mediaId': mediaId, 'documentType': type.apiValue},
    );
    return SupplierEvidenceReview.fromJson(response.requireObject());
  }
}
