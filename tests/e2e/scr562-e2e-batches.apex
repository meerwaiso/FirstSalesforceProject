// [SCRUM-562] Scheduler-Live-Beleg (Architect-Pruefpunkt 1): beide Warnbatches
// manuell im echten Org-Kontext ausfuehren (CronTrigger ist LEER — Org-Step 1
// System.schedule wurde nie gesetzt; das ist ein BEFUND fuer den Report,
// hier wird der Code-Pfad live belegt). Danach Readback der Marker.
Database.executeBatch(new RahmenvertragRiskBatch(), 50);
Database.executeBatch(new RahmenvertragErneuerungBatch(), 50);
System.debug('SCR562-BATCHES ENQUEUED: RiskBatch + ErneuerungBatch, Chunk 50. Marker-Readback separat (async).');