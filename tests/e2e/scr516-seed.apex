// [SCRUM-516][tester] E2E-Seed: zwei Lead-Fixtures, idempotent.
// SCORE: alle drei Feld-Signale gesetzt -> Config (10+15+20) = 45.
// CLOSED: disqualifiziert -> kein Score (AC4), darf nicht in der Mine-Liste stehen.
List<Lead> existing = [SELECT Id FROM Lead WHERE Company LIKE 'TEST-SCRUM-516-%'];
if (!existing.isEmpty()) {
    System.debug('SEED_SKIP bereits vorhanden: ' + existing.size());
    return;
}
List<Lead> fixtures = new List<Lead>{
    new Lead(Company = 'TEST-SCRUM-516-SCORE', LastName = 'Scoring',
             Status = 'Open - Not Contacted', Industry = 'Technology',
             LeadSource = 'Web', NumberOfEmployees = 50),
    new Lead(Company = 'TEST-SCRUM-516-CLOSED', LastName = 'Scoring',
             Status = 'Closed - Not Converted', Industry = 'Technology',
             LeadSource = 'Web', NumberOfEmployees = 50)
};
insert fixtures;
for (Lead l : [SELECT Company, Lead_Score__c, Lead_Score_Reason__c
               FROM Lead WHERE Company LIKE 'TEST-SCRUM-516-%']) {
    System.debug('FIXTURE ' + l.Company + ' score=' + l.Lead_Score__c
                 + ' reason=' + l.Lead_Score_Reason__c);
}