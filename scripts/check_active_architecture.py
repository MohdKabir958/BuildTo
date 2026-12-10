#!/usr/bin/env python3
"""Verify single active Splyzo architecture and prevent reintroduction of old apps."""
from pathlib import Path
root = Path(__file__).resolve().parents[1]
for forbidden in ("backend/src", "backend/prisma/schema.prisma", "backend/prisma/migrations", "apps/driver_app", "demo", ".github/workflows/buildto-customer-apk.yml", ".github/workflows/pr75-default-test-cutover.yml"):
    assert not (root / forbidden).exists(), f"Retired source returned: {forbidden}"
for path, entry in (("apps/customer_app/lib/main.dart", "SplyzoCustomerApp"), ("apps/vendor_app/lib/main.dart", "BuildToSupplierV21App"), ("web/super_admin/src/main.tsx", "<ClerkV21Root />")):
    source = (root / path).read_text()
    assert entry in source, f"Missing active entry: {path}"
    assert not any(marker in source for marker in ("KraveoCustomerApp", "KraveoVendorApp", "BUILDTO_OFFLINE_DEMO", "BUILDTO_SUPPLIER_V21_PREVIEW", "ClerkAdminRoot")), f"Legacy fallback in {path}"
for workflow in (root / ".github/workflows").glob("*.yml"):
    assert "npx prisma generate\n" not in workflow.read_text(), f"Default Prisma generation in {workflow.name}"
print("PASS: one V2.1 backend, schema and three active application entries.")
