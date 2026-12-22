// [SCRUM-547] E2E-Sweep: loescht ALLE Fixture-Artefakte frueherer Läufe (Re-run-Faehigkeit).
// Reihenfolge: Plaene (Kaskade Map+Move) -> Kinder -> Accounts -> Absences.
List<SalesRegionRealignment__c> plans = [
  SELECT Id FROM SalesRegionRealignment__c
  WHERE Id IN (SELECT Realignment__c FROM Realignment_Mapping__c
               WHERE Region_Name__c LIKE 'TEST-SCRUM547%')
];
if (!plans.isEmpty()) delete plans;

List<Opportunity> opps = [SELECT Id FROM Opportunity WHERE Name LIKE 'TEST-SCRUM547%'];
if (!opps.isEmpty()) delete opps;
List<Case> cases = [SELECT Id FROM Case WHERE Subject LIKE 'TEST-SCRUM547%'];
if (!cases.isEmpty()) delete cases;
List<Task> tasks = [SELECT Id FROM Task WHERE Subject LIKE 'TEST-SCRUM547%'];
if (!tasks.isEmpty()) delete tasks;
List<Account> accs = [SELECT Id FROM Account WHERE Name LIKE 'TEST-SCRUM547%'];
if (!accs.isEmpty()) delete accs;

List<Absence__c> abs = [SELECT Id FROM Absence__c
                        WHERE CreatedDate = TODAY AND CreatedById = :UserInfo.getUserId()
                          AND Absent_User__c IN ('005WU000017tBhRYAU', '005WU00001BoXQ9YAN')];
if (!abs.isEmpty()) delete abs;

System.debug('SCR547-SWEEP done plans=' + plans.size() + ' opps=' + opps.size() +
  ' cases=' + cases.size() + ' tasks=' + tasks.size() + ' accounts=' + accs.size() +
  ' absences=' + abs.size());
