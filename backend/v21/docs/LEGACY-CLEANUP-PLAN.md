# Splyzo legacy retirement
The active source tree is restricted to V2.1 Customer, Supplier, Admin, API and database contracts. Keep all V2.1 migration files immutable, plus the active shared design and Clerk packages. Older code and evidence can be recovered from Git history. The old API compatibility tests that exercise the current V2.1 clients against a pinned earlier V2.1 backend are intentionally retained.
Source cleanup never authorizes hosted schema/data deletion.
