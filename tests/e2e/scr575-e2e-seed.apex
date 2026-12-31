// SCRUM-575 E2E-Seed (Tester) — idempotent, AC5-Fixture: ein Termin mit
// Kapazitaet 2, davon 2 Buchungen Booked und 1 Waiting (FIFO-Reihenfolge
// = Requested_At, systemgesetzelt beim Insert).
// Traegt auf einem EIGENEN Kurs (nicht der 574-Fixture) ein, damit 574-Re_runs
// unbeeinflusst bleiben.
Account acc = null;
for (Account cand : [SELECT Id, Name FROM Account]) {
    if (cand.Name == 'TEST-SCRUM575 E2E Kunde') { acc = cand; break; }
}
if (acc == null) {
    acc = new Account(Name = 'TEST-SCRUM575 E2E Kunde');
    insert acc;
}

Course__c c = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c]) {
    if (cand.Title__c == 'TEST-SCRUM575 E2E Kurs') { c = cand; break; }
}
if (c == null) {
    c = new Course__c(Title__c = 'TEST-SCRUM575 E2E Kurs', Price__c = 250,
                      Qualification_Valid_Months__c = 6);
    insert c; // VR XOR erfuellt: months >= 1, never-expires false
}

Course_Date__c d = null;
for (Course_Date__c cand : [SELECT Id, Date__c, Capacity__c FROM Course_Date__c WHERE Course__c = :c.Id]) {
    d = cand; break; // erster (einziger) Termin dieses Kurses
}
if (d == null) {
    d = new Course_Date__c(Course__c = c.Id, Date__c = Date.today().addDays(45),
                           Location_Type__c = 'Own_Premises', Capacity__c = 2);
    insert d; // ohne Trainer: G1-G3 greifen nur bei gesetztem Trainer
} else if (d.Capacity__c != 2) {
    d.Capacity__c = 2; update d; // Zukunft => G4 sperrt nicht
}

// Kontakte A/B/C — LastName-Suffix fuer Memory-Match (Name-Felder nicht
// zuverlaessig SOQL-filterbar, Haus 564).
List<Contact> kontakten = new List<Contact>();
for (String suffix : new List<String>{'A', 'B', 'C'}) {
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, LastName FROM Contact WHERE AccountId = :acc.Id]) {
        if (cand.LastName == 'SCRUM575E2E' + suffix) { vorhanden = cand; break; }
    }
    if (vorhanden == null) {
        vorhanden = new Contact(LastName = 'SCRUM575E2E' + suffix, FirstName = 'Person' + suffix,
                                AccountId = acc.Id, Email = 'scr575e2e' + suffix.toLowerCase() + '@example.invalid');
        insert vorhanden;
    }
    kontakten.add(vorhanden);
}

// Buchungen: Reihenfolge A, B, C — A/B füllen die Kapazität 2 (Booked),
// C läuft auf die Warteliste (Waiting). Bestehende Buchungen bleiben.
List<Id> existing = new List<Id>();
for (Booking__c b : [SELECT Id, Contact__c FROM Booking__c WHERE Course_Date__c = :d.Id]) {
    existing.add(b.Contact__c);
}
List<Booking__c> neu = new List<Booking__c>();
for (Contact k : kontakten) {
    if (!existing.contains(k.Id)) {
        neu.add(new Booking__c(Course_Date__c = d.Id, Contact__c = k.Id));
        // Status system-gesetzt beim Insert (Migration-naht: leer = live)
    }
}
if (!neu.isEmpty()) {
    insert neu; // Trigger entscheidet Booked/Waiting unter Zeilen-Sperre
}

System.debug('SEED575_OK course=' + c.Id + ' date=' + d.Id + ' acc=' + acc.Id
    + ' kA=' + kontakten[0].Id + ' kB=' + kontakten[1].Id + ' kC=' + kontakten[2].Id
    + ' neueBuchungen=' + neu.size());