'use strict';

// V2.1 read-only PostgreSQL schema verifier. Built from the ACTUAL reviewed
// migration SQL, not a loose table-count check or optional product descriptions.
const fs = require('node:fs');
const path = require('node:path');
const migrationName = '20261103_buildto_v21_initial';
const migrationPath = path.resolve(__dirname, '../../prisma/v21/migrations', migrationName, 'migration.sql');
const EXPECTED_MODELS = 72;
const EXPECTED_ENUMS = 35;
const REQUIRED_SPATIAL_INDEXES = [
  'service_area_geocenter_gist',
  'service_area_boundary_gist',
  'address_geopoint_gist'
];
const sql = fs.readFileSync(migrationPath,'utf8');
function all(pattern,text) {return [...text.matchAll(pattern)].map(m=>m[1]);}
function expectSetEqual(actual,expected,label) {
  const a = new Set(actual), e = new Set(expected);
  const missing = [...e].filter(x=>!a.has(x)), extra=[...a].filter(x=>!e.has(x));
  if(missing.length||extra.length)throw new Error('V21_SCHEMA_MISMATCH: '+label+' missing='+
    missing.slice(0,8).join(',')+' extra='+extra.slice(0,8).join(','));
}
function expectedCatalog() {
  const tables=all(/^CREATE TABLE "([^"]+)"\s*\(/gm,sql);
  const enums=all(/^CREATE TYPE "([^"]+)" AS ENUM\s*\(/gm,sql);
  const columns=[];
  for(const m of sql.matchAll(/^CREATE TABLE "([^"]+)"\s*\(([\s\S]*?)^\);/gm)) {
    for(const c of m[2].matchAll(/^\s+"([^"]+)"\s+/gm))columns.push(m[1]+'.'+c[1]);
  }
  const constraints = all(/^ALTER TABLE "[^"]+" ADD CONSTRAINT "([^"]+)"/gm,sql);
  const indexes = all(/^CREATE (?:UNIQUE )?INDEX "?([A-Za-z0-9_]+)"?\s+ON\s+/gm,sql);
  const triggers = all(/^CREATE TRIGGER "?([A-Za-z0-9_]+)"?\s+/gm,sql);
  if(tables.length!==EXPECTED_MODELS||enums.length!==EXPECTED_ENUMS
    ||columns.length<400||constraints.length<60||indexes.length<80||triggers.length<15)
    throw new Error('Invalid approved V2.1 baseline SQL contents.');
  for(const name of REQUIRED_SPATIAL_INDEXES)if(!indexes.includes(name))
    throw new Error('Missing critical spatial migration index '+name);
  return {tables,enums,columns,constraints,indexes,triggers};
}
const BASELINE=expectedCatalog();
const ADDITIONS={
 columns:['RefundRequest.returnRequestId','TaxInvoice.sourceInvoiceId','TaxInvoice.returnRequestId'],
 constraints:['RefundRequest_returnRequestId_fkey','TaxInvoice_sourceInvoiceId_fkey',
 'TaxInvoice_returnRequestId_fkey','refund_proof_required'],
 indexes:['RefundRequest_returnRequestId_key','TaxInvoice_returnRequestId_key',
 'TaxInvoice_sourceInvoiceId_idx'],
 triggers:['buildto_return_refund_guard','buildto_return_credit_note_guard']
};
const PAYOUT_ADDITIONS={
 columns:['SupplierPayoutAccount.validationRef','SupplierPayoutAccount.registeredById',
  'SupplierPayoutAccount.approvedById'],
 constraints:['payout_beneficiary_approval_proof',
  'payout_transfer_terminal_proof'],
 indexes:['SupplierPayoutAccount_providerTokenRef_key',
  'SupplierPayoutAccount_validationRef_key','PayoutTransfer_settlementId_key',
  'buildto_one_active_payout_beneficiary'],
 triggers:['buildto_payout_beneficiary_guard','buildto_payout_transfer_guard',
  'buildto_settlement_paid_guard']
};
const PHOTO_ADDITIONS={
 tables:['CatalogImage'],
 columns:['CatalogImage.id','CatalogImage.mimeType','CatalogImage.bytes','CatalogImage.createdAt','Product.imageUrl']
};
// Reviewed Splyzo v1.1 catalog foundation, independently enumerated.
const V11_CATALOG={
  "tables": [
    "CategoryAllowedUnit",
    "CategoryAttributeDefinition",
    "ProductFamily",
    "ProductGalleryImage",
    "SupplierOperatingSchedule",
    "SupplierOfferDeliverySla",
    "ProductSourcingRequest",
    "ProductSourcingHistory",
    "HomeFeaturedPlacement",
    "ListingDailyDeal",
    "ReturnPolicyVersion",
    "CheckoutDeliveryConfirmation"
  ],
  "columns": [
    "Category.popularOrder",
    "Category.imageId",
    "Product.familyId",
    "Product.optionKey",
    "Product.optionLabel",
    "Product.netWeightKg",
    "Product.physicalIdentityLocked",
    "CatalogImage.uploadedByUserId",
    "CatalogImage.uploadedBySupplierId",
    "CatalogImage.reviewStatus",
    "CatalogImage.proposedProductId",
    "MediaAsset.catalogReviewStatus",
    "ProductGalleryImage.productId",
    "ProductGalleryImage.imageId",
    "ProductGalleryImage.position",
    "ProductGalleryImage.createdAt",
    "CategoryAllowedUnit.categoryId",
    "CategoryAllowedUnit.unitCode",
    "CategoryAllowedUnit.active",
    "CategoryAttributeDefinition.categoryId",
    "CategoryAttributeDefinition.key",
    "CategoryAttributeDefinition.label",
    "CategoryAttributeDefinition.valueType",
    "CategoryAttributeDefinition.unitLabel",
    "CategoryAttributeDefinition.choices",
    "CategoryAttributeDefinition.required",
    "CategoryAttributeDefinition.active",
    "CategoryAttributeDefinition.displayOrder",
    "ProductFamily.id",
    "ProductFamily.code",
    "ProductFamily.name",
    "ProductFamily.categoryId",
    "ProductFamily.brandId",
    "ProductFamily.active",
    "ProductFamily.createdAt",
    "ProductFamily.updatedAt",
    "SupplierOperatingSchedule.id",
    "SupplierOperatingSchedule.supplierId",
    "SupplierOperatingSchedule.revision",
    "SupplierOperatingSchedule.timezone",
    "SupplierOperatingSchedule.weeklyHours",
    "SupplierOperatingSchedule.exceptions",
    "SupplierOperatingSchedule.reviewStatus",
    "SupplierOperatingSchedule.reviewedByUserId",
    "SupplierOperatingSchedule.reviewedAt",
    "SupplierOperatingSchedule.effectiveFrom",
    "SupplierOperatingSchedule.createdAt",
    "SupplierOperatingSchedule.updatedAt",
    "SupplierOfferDeliverySla.id",
    "SupplierOfferDeliverySla.supplierId",
    "SupplierOfferDeliverySla.listingId",
    "SupplierOfferDeliverySla.rateId",
    "SupplierOfferDeliverySla.revision",
    "SupplierOfferDeliverySla.saleUnitCode",
    "SupplierOfferDeliverySla.packSize",
    "SupplierOfferDeliverySla.maxQuantity",
    "SupplierOfferDeliverySla.dispatchMinMinutes",
    "SupplierOfferDeliverySla.dispatchMaxMinutes",
    "SupplierOfferDeliverySla.transitMinMinutes",
    "SupplierOfferDeliverySla.transitMaxMinutes",
    "SupplierOfferDeliverySla.reviewStatus",
    "SupplierOfferDeliverySla.reviewedByUserId",
    "SupplierOfferDeliverySla.reviewedAt",
    "SupplierOfferDeliverySla.validFrom",
    "SupplierOfferDeliverySla.validUntil",
    "SupplierOfferDeliverySla.createdAt",
    "SupplierOfferDeliverySla.updatedAt",
    "ProductSourcingRequest.id",
    "ProductSourcingRequest.publicNumber",
    "ProductSourcingRequest.customerId",
    "ProductSourcingRequest.requestKey",
    "ProductSourcingRequest.requestHash",
    "ProductSourcingRequest.categoryId",
    "ProductSourcingRequest.searchContext",
    "ProductSourcingRequest.materialName",
    "ProductSourcingRequest.brandText",
    "ProductSourcingRequest.sizeText",
    "ProductSourcingRequest.quantityText",
    "ProductSourcingRequest.notes",
    "ProductSourcingRequest.status",
    "ProductSourcingRequest.assignedAdminId",
    "ProductSourcingRequest.assignedSupplierId",
    "ProductSourcingRequest.sourcedProductId",
    "ProductSourcingRequest.duplicateOfId",
    "ProductSourcingRequest.resolutionNote",
    "ProductSourcingRequest.lastActorId",
    "ProductSourcingRequest.version",
    "ProductSourcingRequest.createdAt",
    "ProductSourcingRequest.updatedAt",
    "ProductSourcingHistory.requestId",
    "ProductSourcingHistory.version",
    "ProductSourcingHistory.actorId",
    "ProductSourcingHistory.status",
    "ProductSourcingHistory.assignedAdminId",
    "ProductSourcingHistory.assignedSupplierId",
    "ProductSourcingHistory.sourcedProductId",
    "ProductSourcingHistory.duplicateOfId",
    "ProductSourcingHistory.createdAt",
    "HomeFeaturedPlacement.id",
    "HomeFeaturedPlacement.productId",
    "HomeFeaturedPlacement.areaId",
    "HomeFeaturedPlacement.displayOrder",
    "HomeFeaturedPlacement.startsAt",
    "HomeFeaturedPlacement.endsAt",
    "HomeFeaturedPlacement.active",
    "HomeFeaturedPlacement.reviewedByUserId",
    "HomeFeaturedPlacement.reviewedAt",
    "HomeFeaturedPlacement.createdAt",
    "HomeFeaturedPlacement.updatedAt",
    "ListingDailyDeal.id",
    "ListingDailyDeal.listingId",
    "ListingDailyDeal.areaId",
    "ListingDailyDeal.saleUnitCode",
    "ListingDailyDeal.packSize",
    "ListingDailyDeal.taxRateBps",
    "ListingDailyDeal.taxInclusive",
    "ListingDailyDeal.referencePrice",
    "ListingDailyDeal.dealPrice",
    "ListingDailyDeal.maxOrderQty",
    "ListingDailyDeal.globalQtyLimit",
    "ListingDailyDeal.perCustomerQtyLimit",
    "ListingDailyDeal.startsAt",
    "ListingDailyDeal.endsAt",
    "ListingDailyDeal.reviewStatus",
    "ListingDailyDeal.reviewedByUserId",
    "ListingDailyDeal.reviewedAt",
    "ListingDailyDeal.revokedByUserId",
    "ListingDailyDeal.revokedAt",
    "ListingDailyDeal.createdAt",
    "ListingDailyDeal.updatedAt",
    "SupplierOrderItem.dailyDealId",
    "ReturnPolicyVersion.id",
    "ReturnPolicyVersion.scopeKey",
    "ReturnPolicyVersion.scope",
    "ReturnPolicyVersion.categoryId",
    "ReturnPolicyVersion.listingId",
    "ReturnPolicyVersion.platformVersionId",
    "ReturnPolicyVersion.version",
    "ReturnPolicyVersion.title",
    "ReturnPolicyVersion.returnsAllowed",
    "ReturnPolicyVersion.exchangeAllowed",
    "ReturnPolicyVersion.windowDays",
    "ReturnPolicyVersion.conditions",
    "ReturnPolicyVersion.exclusions",
    "ReturnPolicyVersion.supportInstructions",
    "ReturnPolicyVersion.reviewStatus",
    "ReturnPolicyVersion.reviewedByUserId",
    "ReturnPolicyVersion.reviewedAt",
    "ReturnPolicyVersion.effectiveFrom",
    "ReturnPolicyVersion.revokedByUserId",
    "ReturnPolicyVersion.revokedAt",
    "ReturnPolicyVersion.createdAt",
    "ReturnPolicyVersion.updatedAt",
    "SupplierOrderItem.returnPolicyVersionId",
    "SupplierOrderItem.returnPolicySnapshot",
    "CheckoutDeliveryConfirmation.id","CheckoutDeliveryConfirmation.quoteId","CheckoutDeliveryConfirmation.supplierId","CheckoutDeliveryConfirmation.confirmedByUserId","CheckoutDeliveryConfirmation.confirmedAt","CheckoutDeliveryConfirmation.deliveryFrom","CheckoutDeliveryConfirmation.deliveryUntil","CheckoutDeliveryConfirmation.revokedByUserId","CheckoutDeliveryConfirmation.revokedAt","SupplierOrder.deliveryConfirmationId","SupplierOrder.deliveryConfirmationSnapshot"
  ],
  "constraints": [
    "Category_imageId_fkey",
    "category_popular_order_nonnegative",
    "CategoryAllowedUnit_pkey",
    "CategoryAllowedUnit_categoryId_fkey",
    "CategoryAllowedUnit_unitCode_fkey",
    "CategoryAttributeDefinition_pkey",
    "CategoryAttributeDefinition_categoryId_fkey",
    "category_attribute_definition_valid",
    "ProductFamily_pkey",
    "ProductFamily_categoryId_fkey",
    "ProductFamily_brandId_fkey",
    "product_family_identity_valid",
    "Product_familyId_fkey",
    "product_physical_option_valid",
    "product_net_weight_positive",
    "CatalogImage_uploadedByUserId_fkey",
    "CatalogImage_uploadedBySupplierId_fkey",
    "catalog_image_supplier_uploader_required",
    "ProductGalleryImage_pkey",
    "ProductGalleryImage_productId_fkey",
    "ProductGalleryImage_imageId_fkey",
    "product_gallery_position_range",
    "CatalogImage_proposedProductId_fkey",
    "catalog_image_review_status_valid",
    "media_catalog_review_status_valid",
    "SupplierOperatingSchedule_pkey",
    "SupplierOperatingSchedule_supplierId_fkey",
    "SupplierOperatingSchedule_reviewedByUserId_fkey",
    "supplier_operating_schedule_valid",
    "supplier_operating_schedule_review",
    "SupplierOfferDeliverySla_pkey",
    "SupplierOfferDeliverySla_listingId_supplierId_fkey",
    "SupplierOfferDeliverySla_rateId_supplierId_fkey",
    "SupplierOfferDeliverySla_reviewedByUserId_fkey",
    "supplier_offer_sla_valid",
    "supplier_offer_sla_review",
    "ProductSourcingRequest_pkey",
    "ProductSourcingRequest_customerId_fkey",
    "ProductSourcingRequest_lastActorId_fkey",
    "ProductSourcingRequest_assignedAdminId_fkey",
    "ProductSourcingRequest_assignedSupplierId_fkey",
    "ProductSourcingRequest_categoryId_fkey",
    "ProductSourcingRequest_sourcedProductId_fkey",
    "ProductSourcingRequest_duplicateOfId_fkey",
    "sourcing_request_input_valid",
    "sourcing_request_status_valid",
    "ProductSourcingHistory_pkey",
    "ProductSourcingHistory_requestId_fkey",
    "ProductSourcingHistory_actorId_fkey",
    "HomeFeaturedPlacement_pkey",
    "HomeFeaturedPlacement_productId_fkey",
    "HomeFeaturedPlacement_areaId_fkey",
    "HomeFeaturedPlacement_reviewedByUserId_fkey",
    "featured_placement_valid",
    "ListingDailyDeal_pkey",
    "ListingDailyDeal_listingId_fkey",
    "ListingDailyDeal_areaId_fkey",
    "ListingDailyDeal_reviewedByUserId_fkey",
    "ListingDailyDeal_revokedByUserId_fkey",
    "listing_daily_deal_prices_valid",
    "listing_daily_deal_ist_window",
    "listing_daily_deal_review_valid",
    "SupplierOrderItem_dailyDealId_listingId_fkey",
    "order_line_daily_deal_listing_required",
    "ReturnPolicyVersion_pkey",
    "ReturnPolicyVersion_categoryId_fkey",
    "ReturnPolicyVersion_listingId_fkey",
    "ReturnPolicyVersion_platformVersionId_fkey",
    "ReturnPolicyVersion_reviewedByUserId_fkey",
    "ReturnPolicyVersion_revokedByUserId_fkey",
    "return_policy_scope_valid",
    "return_policy_terms_valid",
    "return_policy_review_valid",
    "SupplierOrderItem_returnPolicyVersionId_fkey",
    "order_return_policy_snapshot_pair",
    "CheckoutDeliveryConfirmation_pkey","CheckoutDeliveryConfirmation_quoteId_fkey","CheckoutDeliveryConfirmation_supplierId_fkey","CheckoutDeliveryConfirmation_confirmedByUserId_fkey","CheckoutDeliveryConfirmation_revokedByUserId_fkey","SupplierOrder_deliveryConfirmationId_fkey","checkout_delivery_confirmation_valid","supplier_order_delivery_confirmation_pair"
  ],
  "indexes": [
    "Category_active_popularOrder_idx",
    "Category_imageId_idx",
    "CategoryAllowedUnit_unitCode_active_idx",
    "CategoryAttributeDefinition_categoryId_active_displayOrder_idx",
    "ProductFamily_code_key",
    "ProductFamily_categoryId_active_idx",
    "ProductFamily_brandId_active_idx",
    "Product_familyId_optionKey_key",
    "ProductGalleryImage_productId_position_key",
    "ProductGalleryImage_imageId_idx",
    "SupplierOperatingSchedule_supplierId_revision_key",
    "SupplierOperatingSchedule_supplierId_effectiveFrom_key",
    "supplier_schedule_review_effective_idx",
    "SupplierListing_id_supplierId_key",
    "SupplierDeliveryRate_id_supplierId_key",
    "SupplierOfferDeliverySla_listingId_rateId_revision_key",
    "supplier_offer_sla_review_valid_idx",
    "ProductSourcingRequest_publicNumber_key",
    "ProductSourcingRequest_customerId_requestKey_key",
    "ProductSourcingRequest_customerId_createdAt_idx",
    "ProductSourcingRequest_status_createdAt_idx",
    "ProductSourcingRequest_assignedSupplierId_status_idx",
    "ProductSourcingRequest_assignedAdminId_status_idx",
    "HomeFeaturedPlacement_active_areaId_displayOrder_idx",
    "HomeFeaturedPlacement_productId_active_idx",
    "ListingDailyDeal_id_listingId_key",
    "ListingDailyDeal_reviewStatus_startsAt_endsAt_idx",
    "ListingDailyDeal_listingId_reviewStatus_idx",
    "SupplierOrderItem_dailyDealId_idx",
    "ReturnPolicyVersion_scopeKey_version_key",
    "ReturnPolicyVersion_scopeKey_effectiveFrom_key",
    "ReturnPolicyVersion_scopeKey_reviewStatus_effectiveFrom_idx",
    "SupplierOrderItem_returnPolicyVersionId_idx",
    "CheckoutDeliveryConfirmation_quoteId_supplierId_key","CheckoutDeliveryConfirmation_supplierId_confirmedAt_idx","SupplierOrder_deliveryConfirmationId_key"
  ],
  "triggers": [
    "buildto_v11_category_acyclic",
    "buildto_v11_family_identity",
    "buildto_v11_product_option_identity",
    "buildto_v11_product_physical_lock",
    "buildto_v11_listing_physical_lock",
    "buildto_v11_catalog_image_legacy_delete_guard",
    "buildto_v11_catalog_photo_provenance_immutable",
    "buildto_v11_operating_schedule_review_lock",
    "buildto_v11_offer_sla_review_lock",
    "buildto_v11_offer_sla_unit_guard",
    "buildto_v11_sourcing_guard",
    "buildto_v11_sourcing_history_write",
    "buildto_v11_sourcing_history_guard",
    "buildto_v11_featured_placement_guard",
    "buildto_v11_daily_deal_guard",
    "buildto_v11_order_deal_lock",
    "buildto_v11_return_policy_guard",
    "buildto_v11_order_return_policy_snapshot",
    "buildto_v11_checkout_delivery_confirmation_guard","buildto_v11_supplier_order_delivery_confirmation_guard"
  ]
};
const PRE_V11={
 ...BASELINE,
 tables:BASELINE.tables.concat(PHOTO_ADDITIONS.tables),
 columns:BASELINE.columns.concat(ADDITIONS.columns,PAYOUT_ADDITIONS.columns,PHOTO_ADDITIONS.columns,["MediaAsset.productId","MediaAsset.position","MediaAsset.purpose","SupplierQuote.freightSnapshot","SupplierOrder.freightSnapshot"]),
 constraints:BASELINE.constraints.concat(ADDITIONS.constraints,PAYOUT_ADDITIONS.constraints,["MediaAsset_productId_fkey","MediaAsset_public_image_guard","supplier_quote_freight_amount","supplier_order_freight_amount"]),
 indexes:BASELINE.indexes.concat(ADDITIONS.indexes,PAYOUT_ADDITIONS.indexes,["MediaAsset_productId_position_idx"]),
 triggers:BASELINE.triggers.concat(ADDITIONS.triggers,PAYOUT_ADDITIONS.triggers,["buildto_quote_freight_immutable","buildto_order_freight_immutable"])
};

const LATEST={...PRE_V11,
 tables:PRE_V11.tables.concat(V11_CATALOG.tables,['RefundProviderReference']),
 columns:PRE_V11.columns.concat(V11_CATALOG.columns,['RefundRequest.supplierOrderId','Address.gpsAccuracyM','Address.gpsCapturedAt','Address.gpsConsentAt','ReturnRequest.claimKind','ReturnItem.receivedQuantity','ReturnItem.receiptCondition','RefundProviderReference.providerRef','RefundProviderReference.refundId','RefundProviderReference.supersedesRef','RefundProviderReference.reviewerId','RefundProviderReference.reviewNote','RefundProviderReference.createdAt','ProductSourcingRequest.originSupplierId','ProductSourcingRequest.originType','CatalogImage.decodeVerifiedAt']),
 constraints:PRE_V11.constraints.concat(V11_CATALOG.constraints,['RefundRequest_supplierOrderId_fkey','refund_exactly_one_source','address_gps_consent_required','ReturnItem_receipt_quantity_check','RefundProviderReference_pkey','RefundProviderReference_refundId_fkey','RefundProviderReference_supersedesRef_fkey','RefundProviderReference_evidence_check','ProductSourcingRequest_originSupplierId_fkey']),
 indexes:PRE_V11.indexes.concat(V11_CATALOG.indexes,['RefundRequest_supplierOrderId_key','RefundProviderReference_refundId_idx','RefundProviderReference_supersedesRef_key','ProductSourcingRequest_originSupplierId_status_idx','SupplierListing_one_visible_offer_per_product']),
 triggers:PRE_V11.triggers.concat(V11_CATALOG.triggers,['buildto_refund_reference_immutable','buildto_refund_reference_register','buildto_refund_reference_insert'])
};

async function verifyExistingSchema(prisma,{baselineOnly=false}={}) {
  const CATALOG=baselineOnly?BASELINE:LATEST;
  const query=async sql => {
    try{return await prisma.$queryRawUnsafe(sql);}catch {
      throw new Error('V21_SCHEMA_INSPECTION_FAILED: read-only PostgreSQL metadata query failed.');
    }
  };
  const tables=(await query(`SELECT tablename AS name FROM pg_catalog.pg_tables WHERE schemaname='public'`))
    .map(x=>x.name).filter(x=>x!=='spatial_ref_sys'&&x!=='_prisma_migrations');
  expectSetEqual(tables,CATALOG.tables,'application tables');
  const enums=(await query(`SELECT t.typname AS name FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace
    WHERE n.nspname='public' AND t.typtype='e'`)).map(x=>x.name);
  expectSetEqual(enums,CATALOG.enums,'enum types');
  const cols=(await query(`SELECT table_name AS table, column_name AS col FROM information_schema.columns
    WHERE table_schema='public'`)).filter(x=>CATALOG.tables.includes(x.table)).map(x=>x.table+'.'+x.col);
  expectSetEqual(cols,CATALOG.columns,'table columns');
  const constraints=(await query(`SELECT conname AS name FROM pg_constraint WHERE connamespace='public'::regnamespace`)).map(x=>x.name);
  for(const name of CATALOG.constraints)if(!constraints.includes(name))
    throw new Error('V21_SCHEMA_MISMATCH: missing SQL constraint '+name);
  const indexes=(await query(`SELECT indexname AS name FROM pg_indexes WHERE schemaname='public'`)).map(x=>x.name);
  for(const name of CATALOG.indexes)if(!indexes.includes(name))
    throw new Error('V21_SCHEMA_MISMATCH: missing SQL index '+name);
  const triggers=(await query(`SELECT tg.tgname AS name FROM pg_trigger tg
    JOIN pg_class c ON c.oid=tg.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND NOT tg.tgisinternal AND tg.tgname LIKE 'buildto_%'`)).map(x=>x.name);
  expectSetEqual(triggers,CATALOG.triggers.filter(x=>x.startsWith('buildto_')),'Buildto triggers');
  const exts=(await query(`SELECT extname AS name FROM pg_extension WHERE extname='postgis'`)).map(x=>x.name);
  if(!exts.includes('postgis'))throw new Error('V21_SCHEMA_MISMATCH: PostGIS extension missing');
  const legacy=(await query(`SELECT tablename AS name FROM pg_tables WHERE schemaname='public'
    AND tablename IN ('MenuItem','Vendor','DriverPartner','OrderGroup','Order')`));
  if(legacy.length)throw new Error('V21_SCHEMA_MISMATCH: legacy Kraveo model tables detected');
  const ledger=(await query(`SELECT EXISTS(SELECT 1 FROM pg_tables WHERE schemaname='public'
    AND tablename='_prisma_migrations') AS present`));
  return {applicationTables:tables.length,enums:enums.length,columns:cols.length,
    guardConstraints:CATALOG.constraints.length,modelIndexes:CATALOG.indexes.length,
    triggers:triggers.length,postgis:true,migrationHistoryExists:ledger[0]?.present===true};
}
module.exports={migrationName,migrationPath,expectedCatalog,verifyExistingSchema,expectSetEqual};
