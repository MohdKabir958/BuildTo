# Default Neon development database cutover

Approved scope: move the development-only Render API from the old Neon staging branch to the existing default branch. The name production is a Neon label, not an authorization for production operations. Preserve the immutable SQL migrations and existing protections.

## Before
The default branch (br-sweet-cake-b5lw07mn) contains the original 72-table schema and one unfinished baseline attempt. The old staging branch (br-noisy-water-b5gc1kgz) has seven completed migrations. Both application datasets were cleared with explicit authorization. The API currently rejects any hostname other than old staging. Its release gate also rejects historical failed attempts even if Prisma officially resolves them.

## After
The target selector defaults to the old host. Explicit default-test selects only the approved direct default branch hostname and neondb; TLS, Clerk, test payment restrictions and local-only loopback rules remain. The migration integrity gate still requires exactly seven successful reviewed checksums, allowing at most one matching, unfinished, officially rolled-back initial attempt. The recovery command verifies the original catalog, exact initial ledger and zero application data before calling pinned Prisma resolve and deploy. It never writes the ledger manually.

## Operator steps (after CI)
1. From backend directory: npm ci; npm run db:v21:parity; npm run db:v21:validate; npm run db:v21:generate.
2. Supply the new direct URL privately in MIGRATION_DATABASE_URL, and set BUILDTO_V21_BASELINE_CONFIRM=default-test:br-sweet-cake-b5lw07mn. Do not paste credentials into GitHub or chat.
3. Run node scripts/v21/recover-default-test.mjs. Stop on any error; do not re-run blindly. Verify seven completed records, no unexpected history, schema parity and zero business records.
4. In Render, set BUILDTO_V21_DATABASE_TARGET=default-test and DATABASE_URL to the approved direct default-branch URL together, keep BUILDTO_V21_ENV=staging, deploy the reviewed main commit. Verify /health and /ready plus actual database linkage and public catalog responses.
5. Only after verification, remove the old staging branch if authorized and Neon permits deletion. Its child branches must be handled separately; do not remove backups implicitly.
6. Seed only after approved v1.1 development; re-provision admin and reference configuration before end-to-end tests.

Rollback: before deleting old staging, restore its URL and select legacy-staging (or remove the target selector). Re-deploy reviewed code. Never reverse the immutable migrations by editing their SQL; retain official history. No external credentials or seed data included.
