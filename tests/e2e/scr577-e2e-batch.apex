// SCRUM-577 E2E-Batch (Tester) -- manuell statt System.schedule: der Batch ist
// in Test-Org NICHT gescheduled (System.schedule = Release-Org-Step, Haus 550).
// Fenster = TODAY+14 am Laufzeit: Seed und Batch am selben Tag ausfuehren.
Database.executeBatch(new CourseViabilityBatch());
System.debug('BATCH577_ENQUEUED window=' + Date.today().addDays(14));