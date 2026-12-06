// [SCRUM-507] E2E-Seed: Finanzübersicht + Statement-Record-Page füttern.
//
// Baut die AC11-Daten über die ECHTE Engine (CommissionStatementService.calculate),
// nicht über Direct-Inserts — die Ansicht soll das liefern, was das Feature liefert.
//
// Verbindliche Zahlen (deterministisch, Ziel 100.000 Q4 2026, 5 %/8 %):
//   Nov 2026: Deal 10.000  -> kumuliert 10.000 < Ziel -> alles Base  -> Total    500,00
//   Dez 2026: Deal 20.000  -> kumuliert 30.000 < Ziel -> alles Base  -> Total  1.000,00
//   Delta Dez-Nov = +500,00. Team-Name = Department des CLI-Users (derzeit leer -> 'Ohne Team').
//
// Idempotent: erst Sweep aller Test-SCRUM507-Fixtures (Kind vor Elternteil),
// dann Neu Aufbau. Abrechnung wird NIE freigegeben (Lock wäre nicht rückholbar) —
// deshalb darf der Sweep nur Draft-Statements löschen und bricht ab, wenn er
// Approved-Fixtures findet.
//
// Ablauf:  sf apex run --file tests/e2e/scr507-seed.apex --target-org Test-Org

User rep = [SELECT Id, Department FROM User WHERE Username = 'devops-agent@cline.test' LIMIT 1];

// ---- 1) Sweep vorheriger Läufe (Kind vor Elternteil) ----
List<Opportunity> oldDeals = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM507-E2E%'];
List<Date> fixtureMonths = new List<Date>{Date.newInstance(2026, 11, 1), Date.newInstance(2026, 12, 1)};
List<Commission_Statement__c> fixStatements = [
    SELECT Id, Status__c FROM Commission_Statement__c
    WHERE Rep__c = :rep.Id AND Period_Month__c IN :fixtureMonths
];
// Ein freigegebenes Fixture-Statement ist per Lock nicht löschbar — dann abbrechen
// statt still falsche Daten zu produzieren.
for (Commission_Statement__c s : fixStatements) {
    if (s.Status__c == 'Approved') {
        throw new SecurityException('Fixture-Statement ' + s.Id + ' ist Approved — Lock verhindert Sweep. Manuell klären (SCRUM-507).');
    }
}
if (!fixStatements.isEmpty()) {
    delete [SELECT Id FROM Commission_Statement_Line__c WHERE Statement__c IN :fixStatements];
    delete fixStatements;
}
if (!oldDeals.isEmpty()) {
    delete [SELECT Id FROM Commission_Event__c WHERE Deal__c IN :oldDeals];
    delete [SELECT Id FROM Deal_Commission_Split__c WHERE Opportunity__c IN :oldDeals];
    delete oldDeals;
}
// Konfig: die Objekte waren zum Seed-Zeitpunkt leer (gemessen 2026-12-06: 0 Zeilen);
// es wird nur gelöscht, was der Seed selbst anlegt (Rep + Q4 2026).
delete [SELECT Id FROM Commission_Rate__c WHERE Rep__c = :rep.Id AND Quarter_Year__c = 2026 AND Quarter_Number__c = 4];
delete [SELECT Id FROM Rep_Quarterly_Target__c WHERE Rep__c = :rep.Id AND Quarter_Year__c = 2026 AND Quarter_Number__c = 4];

// ---- 2) Konfig aufbauen ----
Rep_Quarterly_Target__c target = new Rep_Quarterly_Target__c(
    Rep__c = rep.Id, Quarter_Year__c = 2026, Quarter_Number__c = 4, Target_Amount__c = 100000.00
);
insert target;
Commission_Rate__c rate = new Commission_Rate__c(
    Rep__c = rep.Id, Quarter_Year__c = 2026, Quarter_Number__c = 4,
    Product_Family__c = 'Standard', Base_Rate__c = 5.00, Above_Target_Rate__c = 8.00
);
insert rate;

// ---- 3) Won-Deals + Splits (je ein Split-Record, Summe 100) ----
Opportunity nov = new Opportunity(
    Name = 'TEST-SCRUM507-E2E-NOV', StageName = 'Closed Won',
    Amount = 10000.00, CloseDate = Date.newInstance(2026, 11, 15),
    Commission_Product_Family__c = 'Standard'
);
insert nov;
insert new Deal_Commission_Split__c(Opportunity__c = nov.Id, Rep__c = rep.Id, Share_Percent__c = 100.00);

Opportunity dec = new Opportunity(
    Name = 'TEST-SCRUM507-E2E-DEC', StageName = 'Closed Won',
    Amount = 20000.00, CloseDate = Date.newInstance(2026, 12, 10),
    Commission_Product_Family__c = 'Standard'
);
insert dec;
insert new Deal_Commission_Split__c(Opportunity__c = dec.Id, Rep__c = rep.Id, Share_Percent__c = 100.00);

// ---- 4) Echte Engine laufen lassen ----
List<Commission_Statement__c> novStmt = CommissionStatementService.calculate(
    new Set<Id>{rep.Id}, Date.newInstance(2026, 11, 1));
List<Commission_Statement__c> decStmt = CommissionStatementService.calculate(
    new Set<Id>{rep.Id}, Date.newInstance(2026, 12, 1));

// ---- 5) Selbstprüfung: die UI-Assertionen hängen an diesen Zahlen ----
System.assertEquals(1, novStmt.size(), 'Nov: genau eine Abrechnung');
System.assertEquals(1, decStmt.size(), 'Dez: genau eine Abrechnung');
System.assertEquals(500.00,  [SELECT Total_Commission__c FROM Commission_Statement__c WHERE Id = :novStmt[0].Id].Total_Commission__c, 'Nov-Total muss 500 sein');
System.assertEquals(1000.00, [SELECT Total_Commission__c FROM Commission_Statement__c WHERE Id = :decStmt[0].Id].Total_Commission__c, 'Dez-Total muss 1000 sein');
System.assertEquals('Draft', novStmt[0].Status__c, 'Nov muss Draft sein');
System.assertEquals('Draft', decStmt[0].Status__c, 'Dez muss Draft sein');