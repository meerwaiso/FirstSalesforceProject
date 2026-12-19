// SCRUM-544 AK7 E2E fixture seed (Test-Org, run as CLI user).
// OPEN fixture  -> Report 1 (Status 'Offen')
// ERASED fixture -> Report 2 (Status 'Geloescht', Ausgefuehrt_Am last 12 months)
// Names are preserved (no batch anonymization) so the report rows stay findable.
//
// Both reports are grouped by ACCOUNT.NAME (groupingsDown, Build-Spec §5). A
// ContactList report grouped on Account does NOT surface contacts without an
// account (measured 2026-12-19: account-less fixture -> "Total Records 0 /
// No records returned"), so every fixture gets a dedicated account here. That
// is also the realistic case: an erasure request is recorded on a contact that
// belongs to a company.

// Sweep stale fixtures from interrupted runs (spec owns the TEST-SCRUM-544 namespace).
List<Contact> stale = [SELECT Id FROM Contact WHERE LastName LIKE 'TEST-SCRUM-544%'];
if (!stale.isEmpty()) { delete stale; }
List<Account> staleAcc = [SELECT Id FROM Account WHERE Name LIKE 'TEST-SCRUM-544%'];
if (!staleAcc.isEmpty()) { delete staleAcc; }

Account accOffen = new Account(Name = 'TEST-SCRUM-544-ACC-OFFEN');
Account accGel   = new Account(Name = 'TEST-SCRUM-544-ACC-GEL');
insert new Account[] { accOffen, accGel };

// OPEN: set Datum; the after-insert trigger sets Status='Offen' + consent withdrawal.
Contact openC = new Contact(
    LastName = 'TEST-SCRUM-544-OFFEN',
    AccountId = accOffen.Id,
    Loeschanfrage_Datum__c = Date.today()
);
insert openC;

// ERASED: set the post-batch state directly (batch correctness is covered by the
// Apex regression; the report E2E only needs a findable Geloescht row).
Contact erasedC = new Contact(
    LastName = 'TEST-SCRUM-544-GEL',
    AccountId = accGel.Id,
    Loeschanfrage_Status__c = 'Geloescht',
    Loeschanfrage_Datum__c = Date.today().addDays(-35),
    Loeschung_Ausgefuehrt_Am__c = DateTime.now(),
    Loeschanfrage_Prozess__c = 'Automatisch'
);
insert erasedC;

// Read-back (falsifiable precondition for the spec).
List<Contact> check = [
    SELECT LastName, AccountId, Loeschanfrage_Status__c, Loeschanfrage_Datum__c,
           Loeschanfrage_Faellig_am__c, Loeschung_Ausgefuehrt_Am__c,
           Loeschanfrage_Prozess__c
    FROM Contact WHERE LastName LIKE 'TEST-SCRUM-544%' ORDER BY LastName
];
for (Contact c : check) {
    System.debug('FIXTURE ' + c.LastName
        + ' | acct=' + c.AccountId
        + ' | status=' + c.Loeschanfrage_Status__c
        + ' | datum=' + c.Loeschanfrage_Datum__c
        + ' | faellig=' + c.Loeschanfrage_Faellig_am__c
        + ' | executed=' + c.Loeschung_Ausgefuehrt_Am__c
        + ' | prozess=' + c.Loeschanfrage_Prozess__c);
}