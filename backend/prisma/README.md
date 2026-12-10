# Splyzo database
The sole active Prisma schema is v21/schema.prisma, with its immutable migration history in v21/migrations.
Use npm run db:v21:generate, db:v21:validate, db:v21:parity and db:v21:status.
Use db:v21:deploy-empty only for a confirmed disposable database; use db:v21:deploy only for a reviewed populated upgrade.
Never reset or drop a hosted database. Retired schemas remain available in Git history.
