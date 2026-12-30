'use strict';
// Shared bootstrap gate for every DB-backed suite. Suites mutate the
// database they run against, so instantiation of PrismaClient from the
// ambient DATABASE_URL is refused unless ALL of these hold:
//   1. explicit opt-in: BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST is set
//      (there is NO default allowlist — a loopback URL alone, even to a
//      database named *_test, never opts itself in), and
//   2. the DATABASE_URL host is loopback, and
//   3. the exact "hostname/dbname" (or "hostname:port/dbname") is listed
//      in that allowlist.
// CI sets the opt-in explicitly: backend/package.json test:v21:api sets it
// for the full suite, and the workflows that run a DB suite directly
// (buildto-v21-supplier-s03, splyzo-v11-populated-upgrade) set it in their
// job env next to DATABASE_URL. Locally, export it yourself for your own
// disposable test database, e.g.
//   BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST=127.0.0.1/buildto_v21_test \
//     node --test v21/test/<suite>.test.cjs
const {assertIntegrationTestDatabase,INTEGRATION_ALLOWLIST_ENV}=
 require('../dist/integration-test-gate.js');
function assertIntegrationTestDatabaseFromEnv(env=process.env){
 assertIntegrationTestDatabase(env.DATABASE_URL,env[INTEGRATION_ALLOWLIST_ENV]);
}
module.exports={assertIntegrationTestDatabaseFromEnv};
