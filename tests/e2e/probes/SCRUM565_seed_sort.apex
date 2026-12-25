// SCRUM-565 Sortier-Test-Fixtures (Umbuchungsliste AC7):
//  A) EPR-0007 (Zur_Neuplanung, Normal, SLA 2027-01-01, Key 7301)
//     -> auf Dringlich umstellen (SLA bleibt, Key wird 7300) = Gleichstand-Fall.
//  B) Neuer Zur_Neuplanung + Dringlich -> SLA = +2 AT frueher = Key ~7280
//     = "SLA-Endtermin aufsteigend"-Fall.
//  C) Neuer Zur_Neuplanung + Normal -> SLA 2027-01-01, Key 7301
//     = Vergleichspartner fuer den Gleichstand-Tiebreak (Dringlich vor Normal).
// Erwartete Report-Reihenfolge (Neuplanung_Sortierung aufsteigend):
//   B (~7280) -> A/EPR-0007 (7300, Dringlich) -> C (7301, Normal).
// Hinweis: Auftrag_Beschreibung__c (LongTextArea) ist in SOQL NICHT filterbar
// (gemessen) -> Idempotenzueberprüfung läuft über Status-Zählung.
Account k = [SELECT Id FROM Account WHERE Name = 'TEST-SCRUM565-E2E-Kunde' LIMIT 1];

// A) bestehende Neuplanung (Normal) auf Dringlich umstellen. Gate f: Grund Pflicht.
List<Einsatz__c> normalNp = [SELECT Id, Dringlichkeit__c, SLA_Endtermin__c
                             FROM Einsatz__c
                             WHERE Kunde__r.Name = 'TEST-SCRUM565-E2E-Kunde'
                               AND Status__c = 'Zur_Neuplanung'
                               AND Dringlichkeit__c = 'Normal'
                             LIMIT 1];
if (!normalNp.isEmpty()) {
    Einsatz__c a = normalNp[0];
    a.Dringlichkeit__c = 'Dringlich';
    a.Aenderungs_Grund__c = 'Test SCRUM-565: Sortier-Pruefung Umbuchungsliste (Dringlich vor Normal bei Gleichstand).';
    update a;
}

// B) + C) neue Neuplanungs-Fixtures, idempotent ueber Status-Zählung (1 -> 2 -> 3).
Integer npCount = [SELECT COUNT() FROM Einsatz__c
                   WHERE Kunde__r.Name = 'TEST-SCRUM565-E2E-Kunde'
                     AND Status__c = 'Zur_Neuplanung'];
Date montag = Date.valueOf('2026-12-28');
if (npCount == 1) {
    insert new Einsatz__c(
        Kunde__c = k.Id, Status__c = 'Zur_Neuplanung', Dringlichkeit__c = 'Dringlich',
        Start_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(15, 0, 0, 0)),
        Ende_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(16, 0, 0, 0)),
        Geschaetzte_Dauer__c = 1,
        Auftrag_Beschreibung__c = 'E2E-Fixture: Sortierung Dringlich (frueher SLA).');
}
if (npCount == 2) {
    insert new Einsatz__c(
        Kunde__c = k.Id, Status__c = 'Zur_Neuplanung', Dringlichkeit__c = 'Normal',
        Start_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(16, 0, 0, 0)),
        Ende_Zeitpunkt__c = DateTime.newInstance(montag, Time.newInstance(17, 0, 0, 0)),
        Geschaetzte_Dauer__c = 1,
        Auftrag_Beschreibung__c = 'E2E-Fixture: Sortierung Normal (spaeter SLA).');
}

// Read-back: Keys + erwartete Reihenfolge.
List<Einsatz__c> np = [SELECT Name, Dringlichkeit__c, SLA_Endtermin__c, Neuplanung_Sortierung__c
                       FROM Einsatz__c
                       WHERE Kunde__r.Name = 'TEST-SCRUM565-E2E-Kunde'
                         AND Status__c = 'Zur_Neuplanung'
                       ORDER BY Neuplanung_Sortierung__c ASC];
for (Einsatz__c e : np) {
    System.debug('SORT_ORDER ' + e.Name + ' | ' + e.Dringlichkeit__c + ' | SLA '
                 + String.valueOf(e.SLA_Endtermin__c).substring(0, 10) + ' | Key ' + e.Neuplanung_Sortierung__c);
}
