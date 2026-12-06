// [SCRUM-507] E2E-Cleanup: Fixtures in Kind-vor-Elternteil-Reihenfolge löschen.
// Gespiegelt aus scr507-seed.apex (Sweep-Teil). Approved-Fixtures sind per Lock
// nicht löschbar — dann abbrechen statt still falsche Löschung zu behaupten.
User rep = [SELECT Id FROM User WHERE Username = 'devops-agent@cline.test' LIMIT 1];
List<Opportunity> oldDeals = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM507-E2E%'];
List<Date> fixtureMonths = new List<Date>{Date.newInstance(2026, 11, 1), Date.newInstance(2026, 12, 1)};
List<Commission_Statement__c> fixStatements = [
    SELECT Id, Status__c FROM Commission_Statement__c
    WHERE Rep__c = :rep.Id AND Period_Month__c IN :fixtureMonths
];
for (Commission_Statement__c s : fixStatements) {
    if (s.Status__c == 'Approved') {
        throw new SecurityException('Fixture-Statement ' + s.Id + ' ist Approved — Lock verhindert Cleanup.');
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
delete [SELECT Id FROM Commission_Rate__c WHERE Rep__c = :rep.Id AND Quarter_Year__c = 2026 AND Quarter_Number__c = 4];
delete [SELECT Id FROM Rep_Quarterly_Target__c WHERE Rep__c = :rep.Id AND Quarter_Year__c = 2026 AND Quarter_Number__c = 4];