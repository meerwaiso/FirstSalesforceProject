// SCRUM-550 E2E-Seed (Tester) — idempotente Fixtures fuer tests/e2e/SCRUM-550-kontingent.spec.ts
//
// Laufze-Kontext: anonyme Apex via `sf apex run --file` als CLI-User (devops-agent,
// haelt alle drei SCRUM550-PS). Delete-Guard: Zeitbuchungen koennen in anonymem
// Kontext NICHT geloescht werden (ZeitbuchungTrigger before delete, Ausnahme nur
// Test.isRunningTest()) -> Sweep storniert alte Buchungen (Storniert__c=true,
// Replay ignoriert sie) statt zu loeschen. Monatsabschluss- und Block-Loeschung
// ist nicht guarded.
//
// Fixture-Form:
//   Account  TEST-550-E2E-Kunde   (fixer Name, wiederverwendet)
//   Case     TEST-550-E2E-Fall    (High, auf dem Account)
//   Block frueh: 5 h,   Ablauf today+10   (frueher Ablauf -> zuerst verbraucht, AC2)
//   Block spaet: 40 h,  Ablauf today+300
//   Danach synchroner Voll-Replay: Account.Rest = 45, Naechstes_Ablauf = today+10.
//
// Readback-Zeile: SCR550-E2E-SEEDED acc=<Id> case=<Id> rest=<n> ablauf=<ISO>

// --- Account (anlegen oder wiederverwenden) ---
List<Account> accL = [SELECT Id FROM Account WHERE Name = 'TEST-550-E2E-Kunde' LIMIT 1];
Account acc = accL.isEmpty() ? null : accL[0];
Boolean neu = false;
if (acc == null) {
    acc = new Account(Name = 'TEST-550-E2E-Kunde');
    insert acc;
    neu = true;
} else {
    // Sweep: alte aktive Buchungen stornieren (Delete gesperrt, Storno ist der
    // Design-Weg und fuer den Replay unsichtbar).
    List<Zeitbuchung__c> alt = [SELECT Id FROM Zeitbuchung__c
        WHERE Account__c = :acc.Id AND Storniert__c = false];
    if (!alt.isEmpty()) {
        for (Zeitbuchung__c b : alt) { b.Storniert__c = true; }
        update alt;
    }
    delete [SELECT Id FROM Monatsabschluss__c WHERE Account__c = :acc.Id];
    delete [SELECT Id FROM Stundenblock__c WHERE Account__c = :acc.Id];
}

// --- Case (fix, wiederverwenden) ---
List<Case> cseL = [SELECT Id FROM Case WHERE Subject = 'TEST-550-E2E-Fall'
                   AND AccountId = :acc.Id LIMIT 1];
Case cse = cseL.isEmpty() ? null : cseL[0];
if (cse == null) {
    cse = new Case(AccountId = acc.Id, Subject = 'TEST-550-E2E-Fall',
                   Status = 'New', Origin = 'Web', Priority = 'High');
    insert cse;
}

// --- Zwei Blöcke (früher Ablauf zuerst, AC2-Ordnung) ---
Date heute = Date.today();
insert new Stundenblock__c(Account__c = acc.Id, Anfangs_Stunden__c = 5,
                           Ablaufdatum__c = heute.addDays(10));
insert new Stundenblock__c(Account__c = acc.Id, Anfangs_Stunden__c = 40,
                           Ablaufdatum__c = heute.addDays(300));

// --- Synchroner Voll-Replay (kein Booking => Rest = Anfangs-Summe) ---
KontingentService.recalcAccount(acc.Id);

// --- Readback ---
List<Account> rb = [SELECT Kontingent_Reststunden__c, Kontingent_Naechstes_Ablauf__c
                    FROM Account WHERE Id = :acc.Id];
Account a = rb[0];
System.debug('SCR550-E2E-SEEDED acc=' + acc.Id + ' case=' + cse.Id
             + ' neu=' + neu + ' rest=' + a.Kontingent_Reststunden__c
             + ' ablauf=' + a.Kontingent_Naechstes_Ablauf__c);