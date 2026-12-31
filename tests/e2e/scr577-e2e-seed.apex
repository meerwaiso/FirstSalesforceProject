// SCRUM-577 E2E-Seed (Tester) -- idempotent. Zwei Kurse, fuenf Termine.
// Batch-Fenster = TODAY+14 am LAUFZEIT: Seed + Batch am selben Tag ausfuehren.
// Datumsliterals gerechnet von 2026-12-31 (heute): Fenster = 2027-01-14.
Account acc = null;
for (Account cand : [SELECT Id, Name FROM Account]) {
    if (cand.Name == 'TEST-SCRUM577 Kunde') { acc = cand; break; }
}
if (acc == null) {
    acc = new Account(Name = 'TEST-SCRUM577 Kunde');
    insert acc;
}

Course__c kursA = null; // Batch-Kurs (unter Minimum / ausreichend)
Course__c kursB = null; // Rebook-Kurs (Kaskade)
for (Course__c cand : [SELECT Id, Title__c FROM Course__c]) {
    if (cand.Title__c == 'TEST-SCRUM577 Batch Kurs') kursA = cand;
    if (cand.Title__c == 'TEST-SCRUM577 Rebook Kurs') kursB = cand;
}
if (kursA == null) {
    kursA = new Course__c(Title__c = 'TEST-SCRUM577 Batch Kurs', Price__c = 300,
                          Qualification_Valid_Months__c = 6);
    insert kursA;
}
if (kursB == null) {
    kursB = new Course__c(Title__c = 'TEST-SCRUM577 Rebook Kurs', Price__c = 300,
                          Qualification_Valid_Months__c = 6);
    insert kursB;
}

// Termine: (Kurs, Datum, Kapazitaet, Min) -- B1/B2 teilen das Fenster-Datum,
// unterschieden ueber Capacity.
List<Schema.Course_Date__c> terminSpec = new List<Schema.Course_Date__c>{
    new Schema.Course_Date__c(Course__c = kursA.Id, Date__c = Date.valueOf('2027-01-14'),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Min_Participants__c = 5), // B1
    new Schema.Course_Date__c(Course__c = kursA.Id, Date__c = Date.valueOf('2027-01-14'),
        Location_Type__c = 'Own_Premises', Capacity__c = 8, Min_Participants__c = 5),  // B2
    new Schema.Course_Date__c(Course__c = kursB.Id, Date__c = Date.valueOf('2027-01-20'),
        Location_Type__c = 'Own_Premises', Capacity__c = 3),                            // C1
    new Schema.Course_Date__c(Course__c = kursB.Id, Date__c = Date.valueOf('2027-01-25'),
        Location_Type__c = 'Own_Premises', Capacity__c = 2),                            // C2
    new Schema.Course_Date__c(Course__c = kursB.Id, Date__c = Date.valueOf('2027-01-31'),
        Location_Type__c = 'Own_Premises', Capacity__c = 3)                             // C3
};
Map<String, Id> terminIds = new Map<String, Id>();
for (Course_Date__c cand : [SELECT Id, Date__c, Capacity__c, Course__c FROM Course_Date__c]) {
    for (Schema.Course_Date__c spec : terminSpec) {
        if (cand.Date__c == spec.Date__c && cand.Capacity__c == spec.Capacity__c
                && cand.Course__c == spec.Course__c) {
            String key = String.valueOf(spec.Date__c) + '|' + String.valueOf(spec.Capacity__c.intValue())
                + '|' + (spec.Course__c == kursA.Id ? 'A' : 'B');
            terminIds.put(key, cand.Id);
        }
    }
}
for (Schema.Course_Date__c spec : terminSpec) {
    String key = String.valueOf(spec.Date__c) + '|' + String.valueOf(spec.Capacity__c.intValue())
        + '|' + (spec.Course__c == kursA.Id ? 'A' : 'B');
    if (!terminIds.containsKey(key)) {
        Course_Date__c neu = new Course_Date__c(Course__c = spec.Course__c, Date__c = spec.Date__c,
            Location_Type__c = spec.Location_Type__c, Capacity__c = spec.Capacity__c,
            Min_Participants__c = spec.Min_Participants__c);
        insert neu; // ohne Trainer: 574-Guards G1-G3 greifen nicht
        terminIds.put(key, neu.Id);
    }
}
System.debug('SEED577_B1=' + terminIds.get('2027-01-14|10|A'));
System.debug('SEED577_B2=' + terminIds.get('2027-01-14|8|A'));
System.debug('SEED577_C1=' + terminIds.get('2027-01-20|3|B'));
System.debug('SEED577_C2=' + terminIds.get('2027-01-25|2|B'));
System.debug('SEED577_C3=' + terminIds.get('2027-01-31|3|B'));

// Kontakte: 12 Stueck (B1A/B, B2A-E, C1A-E).
List<String> suffixe = new List<String>{'B1A', 'B1B', 'B2A', 'B2B', 'B2C', 'B2D', 'B2E',
                                        'C1A', 'C1B', 'C1C', 'C1D', 'C1E'};
Map<String, Id> kontaktIds = new Map<String, Id>();
for (String sfx : suffixe) {
    String ln = 'Scr577' + sfx;
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, LastName FROM Contact WHERE AccountId = :acc.Id]) {
        if (cand.LastName == ln) { vorhanden = cand; break; }
    }
    if (vorhanden == null) {
        vorhanden = new Contact(LastName = ln, FirstName = 'Person' + sfx, AccountId = acc.Id,
            Email = 'scr577' + sfx.toLowerCase() + '@example.invalid');
        insert vorhanden;
    }
    kontaktIds.put(sfx, vorhanden.Id);
}

// Buchungen: B1 zwei, B2 fuenf, C1 fuenf (Reihenfolge A..E => Requested_At).
// C1 Kapazitaet 3 => A,B,C Booked; D,E Waiting (575-Status-Entscheidung beim Insert).
List<Booking__c> neu = new List<Booking__c>();
Map<String, List<String>> plan = new Map<String, List<String>>{
    '2027-01-14|10|A' => new List<String>{'B1A', 'B1B'},
    '2027-01-14|8|A'  => new List<String>{'B2A', 'B2B', 'B2C', 'B2D', 'B2E'},
    '2027-01-20|3|B'  => new List<String>{'C1A', 'C1B', 'C1C', 'C1D', 'C1E'}
};
for (String key : plan.keySet()) {
    Id dtId = terminIds.get(key);
    for (String sfx : plan.get(key)) {
        Boolean vorhanden = false;
        for (Booking__c b : [SELECT Id FROM Booking__c
                             WHERE Course_Date__c = :dtId AND Contact__c = :kontaktIds.get(sfx)]) {
            vorhanden = true; break;
        }
        if (!vorhanden) {
            neu.add(new Booking__c(Course_Date__c = dtId, Contact__c = kontaktIds.get(sfx)));
        }
    }
}
if (!neu.isEmpty()) {
    insert neu; // Status system-gesetzt (575-Naht)
}
System.debug('SEED577_OK acc=' + acc.Id + ' neueBuchungen=' + neu.size()
    + ' termine=' + terminIds.size());