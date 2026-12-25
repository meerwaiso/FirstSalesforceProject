// SCRUM-564 E2E-Seed (Tester) — idempotent fixtures, reused across runs.
// RCT/RRS are immutable (AC14): they CANNOT be deleted, hence idempotent seed,
// never delete-and-recreate. Account danger flag is seeded directly for the
// AC11 layout test — the COMPUTATION (approved danger recall -> flag) is
// covered by SCRUM564RecallCoreTest (query at line ~345), this seed only
// proves the UI renders the flag.
Product2 p = [SELECT Id FROM Product2 ORDER BY CreatedDate LIMIT 1];

List<Account> aL = [SELECT Id, Gefaehrlicher_Recall_Aktiv__c FROM Account WHERE Name = 'TEST-564 E2E Kunde'];
Account a = aL.isEmpty() ? null : aL[0];
if (a == null) {
    a = new Account(Name = 'TEST-564 E2E Kunde', BillingCity = 'Leipzig');
    insert a;
}

List<Delivered_Device__c> d1L = [SELECT Id FROM Delivered_Device__c WHERE Serial_Number__c = 'TEST-564-SN-0001'];
Delivered_Device__c d1 = d1L.isEmpty() ? null : d1L[0];
if (d1 == null) {
    d1 = new Delivered_Device__c(Product__c = p.Id, Customer__c = a.Id,
        Delivery_Date__c = Date.today().addDays(-30), Serial_Number__c = 'TEST-564-SN-0001');
    insert d1;
}
List<Delivered_Device__c> d2L = [SELECT Id FROM Delivered_Device__c WHERE Serial_Number__c = 'TEST-564-SN-0002'];
Delivered_Device__c d2 = d2L.isEmpty() ? null : d2L[0];
if (d2 == null) {
    d2 = new Delivered_Device__c(Product__c = p.Id, Customer__c = a.Id,
        Delivery_Date__c = Date.today().addDays(-20), Serial_Number__c = 'TEST-564-SN-0002');
    insert d2;
}

// Problem_Description__c is not SOQL-filterable (measured) — select and match in memory.
Recall__c r = null;
for (Recall__c cand : [SELECT Id, Status__c, Problem_Description__c FROM Recall__c ORDER BY CreatedDate]) {
    if (cand.Problem_Description__c == 'TEST-564 E2E Dichtung fehlerhaft') { r = cand; break; }
}
if (r == null) {
    r = new Recall__c(Product__c = p.Id, Problem_Description__c = 'TEST-564 E2E Dichtung fehlerhaft',
        Severity__c = 'Gefahr_fuer_Personen', Serial_From__c = 'TEST-564-SN-0001', Serial_To__c = 'TEST-564-SN-0002');
    insert r; // starts in Prepared
    // Haus-Befund 561: Default-Felder reflektieren nicht im In-memory-Objekt — fresh re-query.
    r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :r.Id];
}
if (r.Status__c == 'Prepared') {
    r.Status__c = 'Pending_Approval'; // devops-agent holds QM_Manage
    update r;
}

List<Recall_Customer__c> rcuL = [SELECT Id, Status__c FROM Recall_Customer__c WHERE Recall__c = :r.Id AND Account__c = :a.Id];
Recall_Customer__c rcu = rcuL.isEmpty() ? null : rcuL[0];
if (rcu == null) {
    rcu = new Recall_Customer__c(Recall__c = r.Id, Account__c = a.Id, Status__c = 'Not_Informed');
    insert rcu;
}

List<Recall_Contact__c> rctL = [SELECT Id FROM Recall_Contact__c WHERE Recall_Customer__c = :rcu.Id];
Recall_Contact__c rct = rctL.isEmpty() ? null : rctL[0];
if (rct == null) {
    rct = new Recall_Contact__c(Recall_Customer__c = rcu.Id, Person_Confirmed__c = false,
        Channel__c = 'Telefon', Statement__c = 'TEST-564 E2E Erstkontakt (Anrufbeantworter, unbestaetigt)');
    insert rct;
}

List<Affected_Device__c> adpL = [SELECT Id FROM Affected_Device__c WHERE Recall__c = :r.Id AND Device__c = :d1.Id];
Affected_Device__c adp1 = adpL.isEmpty() ? null : adpL[0];
if (adp1 == null) {
    adp1 = new Affected_Device__c(Recall__c = r.Id, Device__c = d1.Id, Account__c = a.Id, Status__c = 'Open');
    insert adp1;
}

List<Recall_Resolution__c> rrsL = [SELECT Id FROM Recall_Resolution__c WHERE Affected_Device__c = :adp1.Id];
Recall_Resolution__c rrs = rrsL.isEmpty() ? null : rrsL[0];
if (rrs == null) {
    rrs = new Recall_Resolution__c(Affected_Device__c = adp1.Id, Resolution_Type__c = 'Repariert',
        Resolution_Date__c = Date.today(), Notes__c = 'TEST-564 E2E Resolution (Reparatur)');
    insert rrs;
}

// AC11 layout seed: flag directly (computation covered by CoreTest, see header).
if (a.Gefaehrlicher_Recall_Aktiv__c != true) {
    a.Gefaehrlicher_Recall_Aktiv__c = true;
    update a;
}


// --- AC12/AC13-Fixtures (Account B mit Case, Account C mit ueberfaelliger Frist) ---

// AC12-Fixture: GESTEMPTELT pro Lauf (Haus 561) — der Test verbraucht den Fixture-RCU
// (Not_Informed -> Informed); RCU-Zeilen sind system-managed und weder editier- noch
// loeschbar, daher kann eine Fixture nicht zurueckgesetzt werden. Jeder Lauf legt einen
// frischen Account+RCU+Case an (Akkumulation in Test-Org dokumentiert, Sweep nicht moeglich).
Long stamp = DateTime.now().getTime();
Account b = new Account(Name = 'TEST-564 E2E Kunde B ' + stamp, BillingCity = 'Dresden');
insert b;
insert new Recall_Customer__c(Recall__c = r.Id, Account__c = b.Id, Status__c = 'Not_Informed');
insert new Case(Subject = 'TEST-564 E2E Fall B ' + stamp, AccountId = b.Id, Origin = 'Web',
    Status = 'New', Priority = 'High', Description = 'TEST-564 E2E: Service-Fall zu Geraet bei Kunde B (AC12-Panel).');

// AC13-Fixture: Account C + RCU (Not_Informed, Frist gestern) -> Overdue-Liste.
List<Account> cL = [SELECT Id FROM Account WHERE Name = 'TEST-564 E2E Kunde C'];
Account c = cL.isEmpty() ? null : cL[0];
if (c == null) { c = new Account(Name = 'TEST-564 E2E Kunde C', BillingCity = 'Koeln'); insert c; }
List<Recall_Customer__c> rcuCL = [SELECT Id FROM Recall_Customer__c WHERE Recall__c = :r.Id AND Account__c = :c.Id];
if (rcuCL.isEmpty()) {
    insert new Recall_Customer__c(Recall__c = r.Id, Account__c = c.Id, Status__c = 'Not_Informed',
        Deadline_At__c = DateTime.now().addDays(-1));
}

System.debug('SEED2_OK stamp=' + stamp + ' accountB=' + b.Id + ' accountC=' + c.Id);

System.debug('SEED_OK recall=' + r.Id + ' account=' + a.Id + ' rcu=' + rcu.Id
    + ' rct=' + rct.Id + ' adp1=' + adp1.Id + ' rrs=' + rrs.Id + ' d1=' + d1.Id);