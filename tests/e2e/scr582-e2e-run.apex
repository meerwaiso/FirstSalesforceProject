// SCRUM-582 LAUF (Tester) -- Migrationlauf mit der Fixture-StaticResource
// (Admin-Pfad, globaler Batch). Mehrfach aufrufbar fuer den Idempotenz-
// Nachweis (AC5): zweiter Lauf muss 0 Insert erzeugen.
Database.executeBatch(new HistoricalParticipationMigration('SCRUM582_HistoricalParticipations'));
System.debug('582_BATCH_ENQUEUED|lauf=' + DateTime.now().format());
System.debug('DONE582_LAUF');