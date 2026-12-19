// SCRUM-544 AK7 E2E fixture seed (Test-Org, run as CLI user).
// OPEN fixture  -> Report 1 (Status 'Offen')
// ERASED fixture -> Report 2 (Status 'Geloescht', Ausgefuehrt_Am last 12 months)
// Names are preserved (no batch anonymization) so the report rows stay findable.

// Sweep stale fixtures from interrupted runs (spec owns the TEST-SCRUM-544 namespace).
List<Contact> stale = [SELECT Id FROM Contact WHERE LastName LIKE 'TEST-SCRUM-544%'];
if (!stale.isEmpty()) { delete stale; }

// OPEN: set Datum; the after-insert trigger sets Status='Offen' + consent withdrawal.
Contact openC = new Contact(
    LastName = 'TEST-SCRUM-544-OFFEN',
    Loeschanfrage_Datum__c = Date.today()
);
insert openC;

// ERASED: set the post-batch state directly (batch correctness is covered by the
// Apex regression; the report E2E only needs a findable Geloescht row).
Contact erasedC = new Contact(
    LastName = 'TEST-SCRUM-544-GEL',
    Loeschanfrage_Status__c = 'Geloescht',
    Loeschanfrage_Datum__c = Date.today().addDays(-35),
    Loeschung_Ausgefuehrt_Am__c = DateTime.now(),
    Loeschanfrage_Prozess__c = 'Automatisch'
);
insert erasedC;

// Read-back (falsifiable precondition for the spec).
List<Contact> check = [
    SELECT LastName, Loeschanfrage_Status__c, Loeschanfrage_Datum__c,
           Loeschanfrage_Faellig_am__c, Loeschung_Ausgefuehrt_Am__c,
           Loeschanfrage_Prozess__c
    FROM Contact WHERE LastName LIKE 'TEST-SCRUM-544%' ORDER BY LastName
];
for (Contact c : check) {
    System.debug('FIXTURE ' + c.LastName
        + ' | status=' + c.Loeschanfrage_Status__c
        + ' | datum=' + c.Loeschanfrage_Datum__c
        + ' | faellig=' + c.Loeschanfrage_Faellig_am__c
        + ' | executed=' + c.Loeschung_Ausgefuehrt_Am__c
        + ' | prozess=' + c.Loeschanfrage_Prozess__c);
}