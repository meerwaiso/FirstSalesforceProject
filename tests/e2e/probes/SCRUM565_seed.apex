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
// Fixture-Fall am eigenen Kunden + verknüpfter offener Einsatz.
// WICHTIG: Fall__c-Update feuert den Case-Rollup NICHT (Fall__c ist kein
// PLANUNGSFELD -> planRelevant=false, gemessen in EinsatzHandler.afterUpdate).
// Der Rollup wird ueber einen NEUEN Einsatz mit gesetztem Fall__c gefeuert
// (afterInsert ruft recomputeCaseRollup immer).
List<Case> kandidat = [SELECT Id FROM Case WHERE AccountId = :k.Id
                  AND Subject = 'TEST-SCRUM565-E2E-Fall' LIMIT 1];
Case fall = kandidat.isEmpty() ? null : kandidat[0];
if (fall == null) {
    fall = new Case(Origin = 'Web', Status = 'New', AccountId = k.Id,
                    Subject = 'TEST-SCRUM565-E2E-Fall');
    insert fall;
}
Integer verknuepft = [SELECT COUNT() FROM Einsatz__c
                      WHERE Fall__c = :fall.Id
                        AND Status__c IN ('Geplant', 'In_Einsatz', 'Zur_Neuplanung')];
if (verknuepft == 0) {
    Date montag2 = Date.valueOf('2026-12-28');
    insert new Einsatz__c(
        Kunde__c = k.Id, Fall__c = fall.Id, Status__c = 'Geplant',
        Start_Zeitpunkt__c = DateTime.newInstance(montag2, Time.newInstance(13, 0, 0, 0)),
        Ende_Zeitpunkt__c = DateTime.newInstance(montag2, Time.newInstance(14, 0, 0, 0)),
        Geschaetzte_Dauer__c = 1,
        Auftrag_Beschreibung__c = 'E2E-Fixture: Rollup-Check am Fixture-Fall.');
}
Einsatz__c geplant = [SELECT Id FROM Einsatz__c
                      WHERE Kunde__r.Name = 'TEST-SCRUM565-E2E-Kunde'
                        AND Status__c = 'Geplant' ORDER BY CreatedDate LIMIT 1];
System.debug('SEED_OK account=' + k.Id + ' fall=' + fall.Id + ' einsatz=' + geplant.Id);
