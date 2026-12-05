# Splyzo v1.1 — listed product physical identity follow-up

## Review finding
PR #76 only required positive netWeightKg and prevented reassignment of grouped option keys. It did not prohibit changing a listed 50 kg item to 25 kg, setting or clearing weight, changing the physical option label, or reassigning a listing to another product.

## Fix
A new ninth additive migration sets Product.physicalIdentityLocked on first listing insertion and backfills products with existing listings. It permanently protects weight (including NULL transitions), family, option key/label, category and brand. A listing cannot change productId. This applies to standalone products and inactive/draft/retired listings as well. The conservative decision is to treat the first listing as the lock point even before sale; corrections to unlisted drafts are allowed, and a materially different product needs a new option and listing. It never unlocks after listing deletion. Regular descriptions, images and price edits are not blocked. The first-listing row write serializes concurrent physical updates with the lock; existing FK protection remains. No old migration file is changed.

## Tests
Add explicit PostgreSQL regression coverage for 50 -> 25 kg, grouped and standalone; weight NULL transitions; unlock attempt; retired/deleted listing; changed label and product reassignment; positive new option, unlisted edit, description and price edit. All fixtures use rollback. API validation for arbitrary typed physical attributes, labels/name/spec consistency and cart/order snapshots remains future API work; this PR is not full T05/T06 acceptance.

## Deployment / rollback
Do not deploy until CI is green. Apply the eighth and ninth migrations together with a compatible backend; active default database currently remains at seven migrations. Preserve all migration history and old staging branches. Before migration, revert PR; after migration use reviewed compensating migration or forward fix, not manual migration-ledger edits. No seed or live database change.
