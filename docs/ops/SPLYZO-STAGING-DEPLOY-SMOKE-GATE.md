# Splyzo staging deploy + live smoke gate (operator runbook)

## Live evidence — exact commit `124bdaf` (checked 2026-12-31 19:23 IST)

This section is dated evidence for one exact commit. It does **not**
carry forward: any newer head supersedes it, and the checks below
must be re-run and this section re-dated with the new exact SHA
before that head is claimed live, delivered as APKs, or merged on
staging proof. Update mechanism: deploy the exact commit (backend +
admin), migrate + seed, run the live smoke with
`EXPECTED_COMMIT=<full SHA>`, then replace the SHA, date and counts
here in the same change that claims the new head. When a fix commit
lands after this evidence, the PR body must carry the new head's
deploy/smoke/admin evidence with its own timestamp; this section
then remains history for `124bdaf` only, never proof for the new head.

At `124bdaf7fd314d256d34cfb707b935c98b5c0fc5`:

- Backend staging is live on the exact commit: `GET /version`
  reports `124bdaf7fd314d256d34cfb707b935c98b5c0fc5`, environment
  `staging`; `/health` and `/ready` pass, and `/api/v2/system`
  includes the master-catalog capability.
- Staging database is migrated (Batch 9 migration applied) and
  seeded (units/categories/brands/products with approved photos,
  settings, commission policy, Prayagraj/Bamrauli area).
- Live smoke passes **16/16** public checks against the exact
  commit (`EXPECTED_COMMIT` set to the full `124bdaf…` SHA),
  re-run 2026-12-31 19:23 IST.
- Admin portal stable origin
  `https://buildto-v21-admin-staging.vercel.app` serves the exact
  same commit `124bdaf` (promoted to the production target, not
  only a preview), HTTP 200 at the same check.
- CI on this head: 50 checks, 48 success, 2 skipped, 0 failure.
  Skipped, named honestly: `public-staging-smoke` and
  `validate-v2-1-contract`. Neither skip is evidence; the waiver
  is only that the live smoke above (16/16, exact commit) plus the
  contract/unit suites in CI cover the same routes for staging
  purposes. It does not waive either check for any later head.
  Name both skips in the PR body; do not claim either passed.

The operator steps below remain the path for the next head. Nothing
here needs a secret pasted into chat or git.

## Origins (exact, no wildcard, no trailing slash)

| Piece | Origin |
| --- | --- |
| Backend API (Render service `buildto-v21-staging`) | `https://buildto-v21-staging.onrender.com` |
| Admin portal (Vercel project `buildto-v21-admin-staging`, verified stable domain) | `https://buildto-v21-admin-staging.vercel.app` |

Do not add per-deployment Vercel preview origins
(`buildto-v21-admin-staging-<hash>-....vercel.app`) to CORS/Clerk lists:
they change every deploy. Preview deployments are SSO-protected; the
stable origin above is the only admin origin to allowlist. A preview
being READY does not prove the stable origin serves that commit —
promote/deploy the exact commit to the production target and re-check.

## 1. Render backend deploy (manual, operator)

1. Render dashboard → service `buildto-v21-staging` → Settings:
   - Branch: `feat/splyzo-master-catalog-toggle` for PR #145 staging
     validation (switch back to the merged branch after merge; never
     leave staging silently tracking a stale branch).
   - Build command (repo root):
     `cd backend && npm ci && npm run db:v21:parity && npm run db:v21:validate && npm run build:v21`
   - Start command: `cd backend && node v21/dist/server.js`
2. Environment (values already in Render; verify, do not paste anywhere):
   - `BUILDTO_V21_ENV=staging`
   - `DATABASE_URL` = the approved Neon staging/test URL with
     `sslmode=require` (or verify-ca/verify-full), and
     `BUILDTO_V21_DATABASE_TARGET` matching that host
     (`legacy-staging` or `default-test`; see `backend/v21/src/config.ts`).
   - `BUILDTO_V21_CORS_ORIGINS=https://buildto-v21-admin-staging.vercel.app`
     (comma-separated; preserve any other explicit legitimate HTTPS
     origin, remove stale/preview/wildcard entries).
   - `CLERK_AUTHORIZED_PARTIES=https://buildto-v21-admin-staging.vercel.app`
     (same rule), and add the same origin in the Clerk dashboard
     (development instance `informed-griffon-7675.clerk.accounts.dev`)
     allowed origins. Native APKs are not browser origins; do not invent
     an APK "origin" for CORS.
   - Existing Clerk issuer/secret/webhook, media S3 and Razorpay TEST
     variables stay as-is. No live Razorpay keys in staging.
   - No commit variable needs setting: Render injects
     `RENDER_GIT_COMMIT` automatically and `GET /version` reports it
     (`BUILDTO_GIT_COMMIT_SHA` remains an explicit override only).
3. Apply migrations against staging before/with the deploy, using the
   direct staging connection as `DATABASE_URL` in a trusted shell
   (never `deploy-empty`, never reset):
   `cd backend && npm run db:v21:deploy`
   Run the pre-deploy checks in `docs/ops/BATCH9-MASTER-CATALOG.md`
   first (legacy DRAFT photo queue, duplicate/no-photo counts).
4. Manual Deploy → Deploy latest commit. Wait for the deploy to be live,
   then verify:
   - `curl https://buildto-v21-staging.onrender.com/health`
   - `curl https://buildto-v21-staging.onrender.com/version`
     → `commit` must equal the exact deployed SHA.
   - `curl https://buildto-v21-staging.onrender.com/ready`

## 2. Seed staging catalog (idempotent, fail-closed)

From a trusted shell with the staging `DATABASE_URL` (never logged):

```sh
cd backend
BUILDTO_V21_ENV=staging \
BUILDTO_STAGING_SEED_CONFIRM=seed-staging-catalog \
BUILDTO_V21_DATABASE_TARGET=<legacy-staging|default-test matching DATABASE_URL host> \
npm run seed:staging
```

The seed refuses every non-approved target and re-running creates no
duplicates. It seeds units/categories/brands/products with photos,
marketplace settings, commission policy and the Prayagraj/Bamrauli area.

## 3. Live smoke (must pass before any APK delivery)

```sh
cd backend
STAGING_API_URL=https://buildto-v21-staging.onrender.com \
EXPECTED_COMMIT=<exact deployed full SHA> \
npm run smoke:staging
```

Optional authenticated checks: also set `SMOKE_CUSTOMER_TOKEN`,
`SMOKE_ADMIN_TOKEN`, `SMOKE_SUPPLIER_TOKEN` + `SMOKE_SUPPLIER_ID`
(short-lived Clerk test session tokens; never logged, never committed).
Public checks already require a non-empty seeded
categories/products/cities journey and the master-catalog capability.

## 4. Vercel admin deploy

Project `buildto-v21-admin-staging` (root `web/super_admin`,
`vercel.json` CSP already points at the Render origin and Clerk host).
Pushes create preview deployments automatically. For the stable origin
to serve an exact commit, deploy/promote that commit to the production
target in Vercel, then open
`https://buildto-v21-admin-staging.vercel.app` and sign in with a Clerk
test admin. Env: `VITE_ADMIN_VERSION=v21`, `VITE_AUTH_MODE=clerk-test`,
`VITE_API_BASE_URL=https://buildto-v21-staging.onrender.com`,
`VITE_SOCKET_URL=https://buildto-v21-staging.onrender.com`, and the
verified Clerk **test** publishable key. No server secret in any
`VITE_` variable.

## 5. APK delivery gate (permanent, in both APK workflows)

`.github/workflows/splyzo-customer-staging-apk.yml` and
`.github/workflows/buildto-supplier-test-apk.yml` run
`backend/v21/scripts/staging-smoke.cjs` **pre-build and pre-upload**:

- Pull request runs: `--route-registration` mode. PR code cannot be live
  on staging yet, so this proves every smoke GET route is registered in
  that commit's `backend/v21/openapi.json`. It does **not** prove the
  live deploy, and a PR artifact is not a delivery.
- Delivery runs (`workflow_dispatch` on the exact branch/commit): live
  mode with `EXPECTED_COMMIT=<exact github.sha>` against
  `STAGING_API_URL` (repo variable `SPLYZO_STAGING_API_URL`, default
  `https://buildto-v21-staging.onrender.com` — the same origin compiled
  into the APK). Staging must already run that exact commit, seeded,
  or the workflow fails before building and again before uploading.
  Optional repo secrets `SPLYZO_SMOKE_CUSTOMER_TOKEN`,
  `SPLYZO_SMOKE_ADMIN_TOKEN`, `SPLYZO_SMOKE_SUPPLIER_TOKEN` and variable
  `SPLYZO_SMOKE_SUPPLIER_ID` enable the authenticated checks.

Delivery order is therefore: merge/deploy backend exact commit → seed →
live smoke passes → dispatch both APK workflows on that same commit →
download artifacts. Any smoke failure = no APK delivery claim.

## Rollback

Redeploy the previous backend commit on Render (migrations/forced-off
listings follow `docs/ops/BATCH9-MASTER-CATALOG.md`); promote the
previous admin deployment on Vercel or remove the admin origin from
`BUILDTO_V21_CORS_ORIGINS`/`CLERK_AUTHORIZED_PARTIES` to stop browser
writes. Never reverse Prisma migrations or delete staging data to roll
back.
