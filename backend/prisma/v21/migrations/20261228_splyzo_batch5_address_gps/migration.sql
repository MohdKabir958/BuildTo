-- Splyzo Batch 5 GPS privacy: address coordinates require explicit consent,
-- a fresh capture timestamp and bounded accuracy. Existing coordinates
-- without consent evidence are cleared rather than silently kept.
BEGIN;

ALTER TABLE "Address" ADD COLUMN "gpsAccuracyM" DECIMAL(10,3);
ALTER TABLE "Address" ADD COLUMN "gpsCapturedAt" TIMESTAMPTZ(3);
ALTER TABLE "Address" ADD COLUMN "gpsConsentAt" TIMESTAMPTZ(3);

UPDATE "Address" SET latitude=NULL, longitude=NULL
 WHERE latitude IS NOT NULL OR longitude IS NOT NULL;

ALTER TABLE "Address" ADD CONSTRAINT "address_gps_consent_required" CHECK (
  (latitude IS NULL AND longitude IS NULL AND "gpsAccuracyM" IS NULL
   AND "gpsCapturedAt" IS NULL AND "gpsConsentAt" IS NULL)
  OR (latitude IS NOT NULL AND longitude IS NOT NULL
   AND "gpsAccuracyM" IS NOT NULL AND "gpsAccuracyM" >= 0
   AND "gpsAccuracyM" <= 500
   AND "gpsCapturedAt" IS NOT NULL AND "gpsConsentAt" IS NOT NULL)
);

COMMIT;
