-- Supplier onboarding: admin can request corrections without rejecting.
ALTER TYPE "ApprovalStatus" ADD VALUE IF NOT EXISTS 'CHANGES_REQUESTED';
