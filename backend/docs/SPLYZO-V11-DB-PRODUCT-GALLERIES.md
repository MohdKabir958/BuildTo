# Splyzo v1.1 — DB B: product gallery foundation

## Before
Product.imageUrl held one cover string. CatalogImage stored public photo bytes; MediaAsset stored object keys and private evidence. The old catalog read selected MediaAsset IDs without a verified public byte-serving contract. The active database has no business photos.

## After and decisions
- ProductGalleryImage joins the existing Product and CatalogImage models. No duplicate byte store or evidence promotion. One image per product per position, positions 0–11 (12 maximum, matching existing media range). Lowest position is the cover, gaps allowed; removing the first attachment promotes the next. Empty gallery has no canonical cover.
- The migration backfills existing exact internal byte-backed cover URLs at position zero; unknown/external legacy URLs and legacy MediaAsset references are retained, never guessed or deleted. API must prefer canonical gallery, keep compatibility cover synchronized and handle any unmigrated legacy references explicitly. Never expose evidence object keys.
- CatalogImage has nullable uploader user/supplier provenance. Supplier requires uploader user. Existing uploads remain unowned; only admin review may adopt them. Ownership, tenant permissions, content validation, approval and draft visibility are API requirements, not claimed here.
- FK RESTRICT protects shared images and category covers; legacy cover deletion guard protects existing string references. Detach is different from deleting bytes. Future API must serialize gallery updates on product, update legacy cover atomically, and only garbage-collect unreferenced bytes after authorization. Do not run concurrent legacy cover writes and blob deletion without API-level coordination.
- Reordering uses one transaction replacing attachments; no duplicate position, no partial save. No photo/metadata seed or live migration.

## Requirements
C04 and T04 database portion: multiple ordered photos and cover. Supplier upload progress, preview/reorder/remove, persistence across photo picker, admin moderation, public detail DTO/image serving, 4-second carousel/manual swipe and accessibility remain backend and app tasks. No full acceptance scenario is passed by this schema alone.

## Verification and rollback
Actual PostgreSQL tests cover ordering, cover promotion, position and duplicate constraints, missing references, evidence separation, shared image preservation, safe deletion and upload provenance. Old migration SQL remains unchanged. Coordinated deployment of migrations 8–10 with compatible backend; before apply revert code, afterward use reviewed forward/compensating migration. Retain all branches, no live DB changes.
