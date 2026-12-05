// SCRUM-506 — Prod Org-Setup S3: den Backfill ONCE ausfuehren (Design S3 / ADR-9:
// kein Scheduler, kein nuesslicher Job — Einmal-Lauf nach dem Deploy).
// Danach SHOULD-vs-DID-Read-back separat (house 449/505).
Database.executeBatch(new DecisionMakerBackfillBatch());
System.debug('S3 BATCH-EXECUTED');