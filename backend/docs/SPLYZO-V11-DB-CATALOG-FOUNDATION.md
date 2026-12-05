# Splyzo v1.1 — database PR A: catalog master and product options

## Scope
Approved v1.1 requirements C01/C02/C03/C04/C05 and traceability scenarios T01/T02/T04/T05 (database foundation only). T06 depends on the exact option-to-listing contract, but cart/checkout behavior is not changed here.

## Before / after / reason
- Category hierarchy existed with parent FK and display order; add cycle prevention, nullable cover image FK to existing CatalogImage and nullable popular order. Null popular order means no curated placement. Admin/API will enforce ancestry activity and publication.
- Product stored description/specification and one cover URL; keep both. Add category-owned typed attribute definitions (TEXT, DECIMAL, INTEGER, BOOLEAN, CHOICE) and allowed selling-unit records. Admin/API must enforce active rules and actual value/unit compatibility; no supplier bypass or API/UI changes are claimed in this PR.
- Product and SupplierListing already separate; add optional ProductFamily, exact family+option key, option label and nullable positive physical net weight. One Product remains one physical option; many SupplierListing records may reference it. Category/brand identity is consistent; a listed, grouped option cannot be reassigned. Existing standalone products remain valid; existing catalog rows are not modified.
- All new model fields are nullable or have conservative defaults; no reference seed, fake offer, or automatic category/unit creation is introduced. Keep existing inventory, price, tax, order, payment, auth and audit architecture.

## Testing
New transactional PostgreSQL/Prisma tests exercise valid category metadata, two options versus two seller offers, self/ancestor cycle prevention, invalid attribute rules, negative order/weight, duplicate options, inconsistent family category/brand, and immutable family/listed option identity. Existing V2.1 CI suite runs with the eighth reviewed migration and strict catalog/checksum gates. Test fixtures roll back. Test status must be recorded from actual CI results, not assumed from authored tests.

## Decisions / exclusions
Reuse CatalogImage for category cover, Product.specification for future typed values, existing Product rows for physical options. Chosen physical model does not infer the reference screenshot's option meaning. Future PRs: product gallery/attachment ownership, supplier master-data request moderation, listing compatibility and snapshot contracts, delivery schedules/exceptions/ETA, sourcing, merchandising/deals/ranking, versioned returns policy. No full T01–T14 acceptance scenario is passed by this PR.

## Deployment and rollback
The deployed default test DB stays at seven migrations until coordinated migration plus compatible backend release. Current release gate intentionally rejects an unreviewed migration. Do not apply this new migration to old staging or child branches. Once CI passes, merge only reviewed changes. Apply official Prisma migrate deploy against verified default test database as part of coordinated release, not via the one-time PR75 recovery. Before application, reverting this PR restores code; after application, retain immutable history and use a reviewed compensating migration (or compatible roll-forward) rather than deleting ledger entries or blindly dropping schema. No destructive down migration; no branch deletion.
