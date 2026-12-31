// SCRUM-576 E2E-Seed (Tester) — idempotent. 7 Szenarien mit per Python
// (unabhaengige Werktag-Rechnung, 31.12.2026) berechneten Termindaten.
// Preis 400 EUR: free=0, half=200, full=400.
// Feiertag H=2027-01-14 liegt nur im S4-Fenster (S4: N=9 statt 10 -> half).
Account acc = null;
for (Account cand : [SELECT Id, Name FROM Account]) {
    if (cand.Name == 'TEST-SCRUM576 Kunde') { acc = cand; break; }
}
if (acc == null) {
    acc = new Account(Name = 'TEST-SCRUM576 Kunde');
    insert acc;
}

Course__c c = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c]) {
    if (cand.Title__c == 'TEST-SCRUM576 E2E Kurs') { c = cand; break; }
}
if (c == null) {
    c = new Course__c(Title__c = 'TEST-SCRUM576 E2E Kurs', Price__c = 400,
                      Qualification_Valid_Months__c = 6);
    insert c; // VR XOR: months >= 1, never-expires false
}

// Feiertag H (SCRUM-550 Objekt, CLI-User hat SCRUM550_Innendienst).
Feiertag__c h = null;
for (Feiertag__c cand : [SELECT Id FROM Feiertag__c WHERE Datum__c = Date.valueOf('2027-01-14')]) {
    h = cand; break;
}
if (h == null) {
    h = new Feiertag__c(Bezeichnung__c = 'Tester E2E Feiertag 576',
                        Datum__c = Date.valueOf('2027-01-14'));
    insert h;
}

// Termine: 6 unterscheidliche Daten (S3/S5 teilen 2027-01-01), Kapazitaet 2.
Map<String, Date> terminDaten = new Map<String, Date>();
terminDaten.put('S3', Date.valueOf('2027-01-01'));
terminDaten.put('S5', Date.valueOf('2027-01-01'));
terminDaten.put('S6', Date.valueOf('2027-01-02'));
terminDaten.put('S2', Date.valueOf('2027-01-12'));
terminDaten.put('S4', Date.valueOf('2027-01-15'));
terminDaten.put('S7', Date.valueOf('2027-01-20'));
terminDaten.put('S1', Date.valueOf('2027-01-25'));

Map<Date, Id> terminIds = new Map<Date, Id>();
for (Course_Date__c cand : [SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = :c.Id]) {
    terminIds.put(cand.Date__c, cand.Id);
}
for (Date dt : terminDaten.values()) {
    if (!terminIds.containsKey(dt)) {
        Course_Date__c d = new Course_Date__c(Course__c = c.Id, Date__c = dt,
                                              Location_Type__c = 'Own_Premises',
                                              Capacity__c = 2);
        insert d; // ohne Trainer: G1-G3 greifen nur bei gesetztem Trainer
        terminIds.put(dt, d.Id);
    }
}

// Kontakte + Buchungen (Match ueber LastName / Datum+Kontakt).
Map<String, Id> kontaktIds = new Map<String, Id>();
for (String s : new List<String>{'S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7'}) {
    String ln = 'Scr576' + s;
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, LastName FROM Contact WHERE AccountId = :acc.Id]) {
        if (cand.LastName == ln) { vorhanden = cand; break; }
    }
    if (vorhanden == null) {
        vorhanden = new Contact(LastName = ln, FirstName = 'Person' + s,
                                AccountId = acc.Id,
                                Email = 'scr576' + s.toLowerCase() + '@example.invalid');
        insert vorhanden;
    }
    kontaktIds.put(s, vorhanden.Id);
}

List<Booking__c> neu = new List<Booking__c>();
for (String s : new List<String>{'S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7'}) {
    Id dtId = terminIds.get(terminDaten.get(s));
    Boolean vorhanden = false;
    for (Booking__c b : [SELECT Id FROM Booking__c
                         WHERE Course_Date__c = :dtId AND Contact__c = :kontaktIds.get(s)]) {
        vorhanden = true; break;
    }
    if (!vorhanden) {
        neu.add(new Booking__c(Course_Date__c = dtId, Contact__c = kontaktIds.get(s)));
        // Status system-gesetzt beim Insert (575-Naht: leer = live)
    }
}
if (!neu.isEmpty()) {
    insert neu; // Trigger entscheidet Booked (Kapazitaet 2, max 2 pro Termin)
}

System.debug('SEED576_OK course=' + c.Id + ' acc=' + acc.Id + ' feiertag=' + h.Id
    + ' termine=' + terminIds.size() + ' neueBuchungen=' + neu.size());