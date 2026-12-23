// SCRUM-555 E2E-Cleanup (Tester): sweepet NUR die E2E-Fixtures des Specs.
// Die R2-Fixtures (TEST-555-R2-*) bleiben als Repro-Daten fuer SCRUM-558 bis zum
// Abschluss der Story (angekuendigt in SCRUM-555 Kommentar 24997) — ihr Sweep ist
// ein separater, manuell ausgefuehrter Schritt am Runde-3-Ende (gleiche Struktur,
// Prefix TEST-555-R2, Kinder zuerst).
// Readback: SCR555-E2E-CLEANED rest=0
List<Account> acc = [SELECT Id FROM Account WHERE Name LIKE 'TEST-555-E2E%'];
if (!acc.isEmpty()) {
    List<Referenzanfrage__c> req = [SELECT Id FROM Referenzanfrage__c
        WHERE Account__c IN :acc];
    if (!req.isEmpty()) { delete req; }
    List<Case> cse = [SELECT Id FROM Case WHERE AccountId IN :acc];
    if (!cse.isEmpty()) { delete cse; }
    delete acc;
}
List<Opportunity> opp = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-555-E2E%'];
if (!opp.isEmpty()) { delete opp; }
List<Account> rest = [SELECT Id FROM Account WHERE Name LIKE 'TEST-555-E2E%'];
System.debug('SCR555-E2E-CLEANED rest=' + rest.size());