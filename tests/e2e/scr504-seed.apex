// [SCRUM-504][tester] E2E-Seed v3 (idempotent, KLEIN): nur Account-Fixtures mit direkt
// gesetzten Daten — KEINE 501-Events. Grund: STORAGE_LIMIT_EXCEEDED beim Re-Seed
// (gelöschte Fixtures liegen im Papierenkorb und belegen weiter Storage; 501 Events
// passten einmal, nicht doppelt). AC9-Grenze (500+ Aktivitäten, <=6 SOQL <=1 DML)
// beweist SCRUM504LastContactTest (Apex); der E2E-Render misst die echte 317-Zeilen-Liste.
// Ensure-Semantik: existieren TEST-504-E2E-Konten, wird nichts angelegt (Re-Runs sicher).
List<Account> existing = [SELECT Id FROM Account WHERE Name LIKE 'TEST-504-E2E%' LIMIT 1];
if (!existing.isEmpty()) {
    System.debug('SEED_SKIP bereits vorhanden');
    return;
}
User other = [SELECT Id FROM User WHERE Username = 'meerwais.osmani@resourceful-bear-6f1u4j.com' LIMIT 1];
Date t = Date.today();
List<Account> fixtures = new List<Account>{
    new Account(Name = 'TEST-504-E2E-NEVER'),                                          // nie kontaktiert -> zuerst
    new Account(Name = 'TEST-504-E2E-D120', Last_Contact_Date__c = t.addDays(-120)),  // 120 Tage
    new Account(Name = 'TEST-504-E2E-CHAN', Last_Contact_Date__c = t.addDays(-100),   // 100 Tage + Kanal/Von
                 Last_Contact_Channel__c = 'Email', Last_Contact_By__c = 'Tester Seed Name'),
    new Account(Name = 'TEST-504-E2E-D95',  Last_Contact_Date__c = t.addDays(-95)),   // 95 Tage
    new Account(Name = 'TEST-504-E2E-D91A', Last_Contact_Date__c = t.addDays(-91)),   // 91 (Tie, Name A)
    new Account(Name = 'TEST-504-E2E-D91B', Last_Contact_Date__c = t.addDays(-91)),   // 91 (Tie, Name B)
    new Account(Name = 'TEST-504-E2E-D90',  Last_Contact_Date__c = t.addDays(-90)),   // Grenze: NICHT in Liste
    new Account(Name = 'TEST-504-E2E-INACT', Is_Inactive__c = true),                   // AC7: nie in Liste
    new Account(Name = 'TEST-504-E2E-FOREIGN', OwnerId = other.Id)                     // AC5: nicht in Liste
};
insert fixtures;
System.debug('SEED_DONE accounts=' + fixtures.size());