// SCRUM-574 E2E-Seed (Tester) — idempotent, reused across runs.
// Trainer = CLI-User devops-agent (haelt beide PS; Absenz-Fenster 2026-10/11 vergangen,
// Fixture-Datum today+30 => G2-conflict-frei, gemessen 31.12.2026).
User trainer = [SELECT Id, Name FROM User WHERE Username = 'devops-agent@cline.test' LIMIT 1];
Product2 p = [SELECT Id, Name FROM Product2 WHERE Name = 'Wheeled Assembly System' LIMIT 1];

Course__c c = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c]) {
    if (cand.Title__c == 'TEST-SCRUM574 Robotik Basics') { c = cand; break; }
}
if (c == null) {
    c = new Course__c(Title__c = 'TEST-SCRUM574 Robotik Basics', Price__c = 500,
                      Qualification_Valid_Months__c = 12);
    insert c; // VR XOR: months>=1, never-expires false
}

if ([SELECT Count() FROM Course_Trainer__c WHERE Course__c = :c.Id AND Trainer__c = :trainer.Id] == 0) {
    insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id); // G1-Vorbedingung
}
if ([SELECT Count() FROM Course_Device_Model__c WHERE Course__c = :c.Id AND Product__c = :p.Id] == 0) {
    insert new Course_Device_Model__c(Course__c = c.Id, Product__c = p.Id);
}

Date d = Date.today().addDays(30);
Course_Date__c cd = null;
for (Course_Date__c cand : [SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = :c.Id]) { cd = cand; break; }
if (cd == null) {
    cd = new Course_Date__c(Course__c = c.Id, Date__c = d, Location_Type__c = 'Own_Premises',
                            Trainer__c = trainer.Id, Capacity__c = 10, Min_Participants__c = 3);
    insert cd; // G1 erfuellt (Junction vorher), G2/G3 confict-frei
} else if (cd.Date__c != d) {
    cd.Date__c = d; update cd; // zukunftesweis => G4 sperrt nicht
}

System.debug('SEED574_OK course=' + c.Id + ' date=' + cd.Id + ' trainer=' + trainer.Id + ' product=' + p.Id);