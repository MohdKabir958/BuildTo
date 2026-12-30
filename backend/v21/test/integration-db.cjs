'use strict';
// Shared bootstrap gate for every DB-backed suite. Suites mutate the
// database they run against, so instantiation of PrismaClient from the
// ambient DATABASE_URL is refused unless the target is BOTH loopback AND
// allowlisted (integration-test-gate). The explicit allowlist env
// (BUILDTO_V21_INTEGRATION_TEST_DB_ALLOWLIST) replaces the default below;
// the default is only the exact disposable CI database name on loopback,
// so direct `node --test v21/test/<suite>` CI runs against that disposable
// DB keep working while a loopback production copy (any other db name) or
// any remote host is refused before a client exists.
const {assertIntegrationTestDatabase,INTEGRATION_ALLOWLIST_ENV}=
 require('../dist/integration-test-gate.js');
const DEFAULT_INTEGRATION_TEST_DB_ALLOWLIST=
 '127.0.0.1/buildto_v21_test,localhost/buildto_v21_test,'+
 '[::1]/buildto_v21_test';
function assertIntegrationTestDatabaseFromEnv(env=process.env){
 assertIntegrationTestDatabase(env.DATABASE_URL,
  env[INTEGRATION_ALLOWLIST_ENV]||DEFAULT_INTEGRATION_TEST_DB_ALLOWLIST);
}
module.exports={assertIntegrationTestDatabaseFromEnv,
 DEFAULT_INTEGRATION_TEST_DB_ALLOWLIST};
