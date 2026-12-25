// SCRUM-565 E2E-Fixture-Seed (idempotent) — wird von der Spec via sf apex run aufgerufen.
// Legt (nur wenn nicht vorhanden) den Test-Kunden + 2 Einsatz-Fixtures an.
// Hinweis: Loeschen ist per Delete-Guard nur nach Absage moeglich -> Fixtures
// bleiben stehen (TEST-Praefix, begrenzt: ein Satz pro Seed, nicht pro Lauf).
Account k = [SELECT Id FROM Account WHERE Name = 'TEST-SCRUM565-E2E-Kunde' LIMIT 1];
if (k == null) {
    k = new Account(Name = 'TEST-SCRUM565-E2E-Kunde');
    insert k;
}
Integer existing = [SELECT COUNT() FROM Einsatz__c WHERE Kunde__r.Name = 'TEST-SCRUM565-E2E-Kunde'];
if (existing == 0) {
    Date montag = Date.valueOf('2026-12-28'); // Fix-Montag (Einmal-Seed, dokumentiert in der Spec)
    insert new Einsatz__c(
        Kunde__c = k.Id, Status__c = 'Geplant',
        Start_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(9, 0, 0, 0)),
        Ende_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(10, 0, 0, 0)),
        Geschaetzte_Dauer__c = 1, Qualifikation_Benoetigt__c = 'Schaltschrank',
        Auftrag_Beschreibung__c = 'E2E-Fixture: Planungsseite pruefen.');
    insert new Einsatz__c(
        Kunde__c = k.Id, Status__c = 'Zur_Neuplanung',
        Start_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(11, 0, 0, 0)),
        Ende_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(12, 0, 0, 0)),
        Geschaetzte_Dauer__c = 1,
        Auftrag_Beschreibung__c = 'E2E-Fixture: Neuplanungsliste pruefen.');
}
// Fall-Verknuepfung fuer den Geplant-Einsatz (AC14-Rollup-Test braucht einen Fall).
Einsatz__c geplant = [SELECT Id, Fall__c FROM Einsatz__c
                      WHERE Kunde__r.Name = 'TEST-SCRUM565-E2E-Kunde'
                        AND Status__c = 'Geplant' LIMIT 1];
Case fall = null;
if (geplant.Fall__c != null) {
    fall = [SELECT Id FROM Case WHERE Id = :geplant.Fall__c LIMIT 1];
}
if (fall == null) {
    fall = new Case(Origin = 'Web', Status = 'New', AccountId = k.Id,
                    Subject = 'TEST-SCRUM565-E2E-Fall');
    insert fall;
    // Gate f (Planungsaenderung braucht Grund) umgehen ueber suppress nicht
    // moeglich (TestVisible) -> direkt per Anon-Update mit Grund:
    geplant.Fall__c = fall.Id;
    update geplant; // Aenderungs_Grund nicht noetig: Fall__c ist kein PLANUNGSFELD (gemessen).
}
System.debug('SEED_OK account=' + k.Id + ' fall=' + fall.Id + ' einsatz=' + geplant.Id);
