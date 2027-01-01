// SCRUM-580 FIXTUR (Tester) -- Erinnerungs- + Uebersichts-Szenario.
// Account A (Owner = CLI-User, Befund 25271), Account B (Owner = CLI).
// Kurse:
//   R1 'TEST-SCRUM580 R Kurs'   Gueltigkeit 2 Monate, Modell X,
//       Termine R-T1 (heute+5, Attendance) + R-T2 (heute+20, Daempfung)
//   R3 'TEST-SCRUM580 Fern Kurs' Gueltigkeit 4 Monate -> Valid_Until
//       ausserhalb Fensters [heute, heute+3M]
//   R4 'TEST-SCRUM580 Gap Kurs' Gueltigkeit 1 Monat, Modell Z, Termin
//       HEUTE-40 -> Qualifikation ABGELAUFEN (Luecken-Flag-Steuergruppe)
// Kontakte auf A: R-A (Booked-Daempfung), R-B (erinnern), R-C (Fenster
//   raus), R-D (Waiting -- daempft NICHT, Ruling 25265a), R-G (abgelaufen,
//   Modell Z -> Luecken-Flag), R-H (Scoping: wandert spaeter nach B).
Id cliUser = UserInfo.getUserId();
Account a = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
Account b = [SELECT Id, OwnerId FROM Account WHERE Name = 'TEST-SCRUM578 Firma B' LIMIT 1];
System.debug('580_OWNER|A=' + a.OwnerId + '|B=' + b.OwnerId);

// --- Produkt Z (nur Name noetig, gemessen: X/Y haben ProductCode null) ---
Id prodZ = null;
for (Product2 cand : [SELECT Id FROM Product2 WHERE Name = 'TEST-SCRUM580 Modell Z' LIMIT 1]) {
    prodZ = cand.Id;
}
if (prodZ == null) {
    Product2 p = new Product2(Name = 'TEST-SCRUM580 Modell Z');
    insert p;
    prodZ = p.Id;
}
System.debug('580_PROD_Z|' + prodZ);

// --- Kurse (idempotent) ---
Course__c r1 = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c WHERE Title__c = 'TEST-SCRUM580 R Kurs' LIMIT 1]) {
    r1 = cand;
}
if (r1 == null) {
    r1 = new Course__c(Title__c = 'TEST-SCRUM580 R Kurs', Price__c = 300,
        Qualification_Valid_Months__c = 2);
    insert r1;
}
Course__c r3 = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c WHERE Title__c = 'TEST-SCRUM580 Fern Kurs' LIMIT 1]) {
    r3 = cand;
}
if (r3 == null) {
    r3 = new Course__c(Title__c = 'TEST-SCRUM580 Fern Kurs', Price__c = 300,
        Qualification_Valid_Months__c = 4);
    insert r3;
}
Course__c r4 = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c WHERE Title__c = 'TEST-SCRUM580 Gap Kurs' LIMIT 1]) {
    r4 = cand;
}
if (r4 == null) {
    r4 = new Course__c(Title__c = 'TEST-SCRUM580 Gap Kurs', Price__c = 300,
        Qualification_Valid_Months__c = 1);
    insert r4;
}

// --- Course_Device_Model__c: R1 -> X, R3 -> X, R4 -> Z ---
Id prodX = [SELECT Id FROM Product2 WHERE Name = 'TEST-SCRUM578 Modell X' LIMIT 1].Id;
Set<String> dmKeys = new Set<String>();
for (Course_Device_Model__c cand : [SELECT Course__c, Product__c FROM Course_Device_Model__c
                                    WHERE Course__c IN :new List<Id>{r1.Id, r3.Id, r4.Id}]) {
    dmKeys.add(cand.Course__c + '|' + cand.Product__c);
}
List<Course_Device_Model__c> dmIns = new List<Course_Device_Model__c>();
if (!dmKeys.contains(r1.Id + '|' + prodX)) dmIns.add(new Course_Device_Model__c(Course__c = r1.Id, Product__c = prodX));
if (!dmKeys.contains(r3.Id + '|' + prodX)) dmIns.add(new Course_Device_Model__c(Course__c = r3.Id, Product__c = prodX));
if (!dmKeys.contains(r4.Id + '|' + prodZ)) dmIns.add(new Course_Device_Model__c(Course__c = r4.Id, Product__c = prodZ));
if (!dmIns.isEmpty()) insert dmIns;

// --- Junction VOR Trainer__c (574-G1) ---
Set<String> jkKeys = new Set<String>();
for (Course_Trainer__c cand : [SELECT Course__c, Trainer__c FROM Course_Trainer__c
                               WHERE Course__c IN :new List<Id>{r1.Id, r3.Id, r4.Id}]) {
    jkKeys.add(cand.Course__c + '|' + cand.Trainer__c);
}
List<Course_Trainer__c> jkIns = new List<Course_Trainer__c>();
for (Course__c k : new List<Course__c>{r1, r3, r4}) {
    if (!jkKeys.contains(k.Id + '|' + cliUser)) jkIns.add(new Course_Trainer__c(Course__c = k.Id, Trainer__c = cliUser));
}
if (!jkIns.isEmpty()) insert jkIns;

// --- Termine ---
List<Course_Date__c> neuT = new List<Course_Date__c>();
Set<String> tKeys = new Set<String>();
for (Course_Date__c cand : [SELECT Id, Date__c, Course__c FROM Course_Date__c
                            WHERE Course__c IN :new List<Id>{r1.Id, r3.Id, r4.Id}]) {
    tKeys.add(cand.Course__c + '|' + String.valueOf(cand.Date__c));
}
if (!tKeys.contains(r1.Id + '|' + String.valueOf(Date.today().addDays(5))))
    neuT.add(new Course_Date__c(Course__c = r1.Id, Date__c = Date.today().addDays(5),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
if (!tKeys.contains(r1.Id + '|' + String.valueOf(Date.today().addDays(20))))
    neuT.add(new Course_Date__c(Course__c = r1.Id, Date__c = Date.today().addDays(20),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
if (!tKeys.contains(r3.Id + '|' + String.valueOf(Date.today().addDays(5))))
    neuT.add(new Course_Date__c(Course__c = r3.Id, Date__c = Date.today().addDays(5),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
if (!tKeys.contains(r4.Id + '|' + String.valueOf(Date.today().addDays(-40))))
    neuT.add(new Course_Date__c(Course__c = r4.Id, Date__c = Date.today().addDays(-40),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
if (!neuT.isEmpty()) insert neuT;

Map<String, Id> tIds = new Map<String, Id>();
for (Course_Date__c cand : [SELECT Id, Date__c, Course__c FROM Course_Date__c
                            WHERE Course__c IN :new List<Id>{r1.Id, r3.Id, r4.Id}]) {
    tIds.put(cand.Course__c + '|' + String.valueOf(cand.Date__c), cand.Id);
}
Id rT1 = tIds.get(r1.Id + '|' + String.valueOf(Date.today().addDays(5)));
Id rT2 = tIds.get(r1.Id + '|' + String.valueOf(Date.today().addDays(20)));
Id rT3 = tIds.get(r3.Id + '|' + String.valueOf(Date.today().addDays(5)));
Id rT4 = tIds.get(r4.Id + '|' + String.valueOf(Date.today().addDays(-40)));
System.debug('580_TERMINE|T1=' + rT1 + '|T2=' + rT2 + '|T3=' + rT3 + '|T4=' + rT4);

// --- Kontakte auf A ---
Map<String, Id> kIds = new Map<String, Id>();
for (String ln : new List<String>{'Scr580A', 'Scr580B', 'Scr580C', 'Scr580D', 'Scr580G', 'Scr580H'}) {
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, LastName, AccountId FROM Contact WHERE AccountId = :a.Id]) {
        if (cand.LastName == ln) { vorhanden = cand; break; }
    }
    if (vorhanden == null) {
        vorhanden = new Contact(LastName = ln, FirstName = 'Person' + ln, AccountId = a.Id,
            Email = ln.toLowerCase() + '@example.invalid');
        insert vorhanden;
    }
    kIds.put(ln, vorhanden.Id);
}
System.debug('580_KONTAKTE|A=' + kIds.get('Scr580A') + '|B=' + kIds.get('Scr580B')
    + '|C=' + kIds.get('Scr580C') + '|D=' + kIds.get('Scr580D')
    + '|G=' + kIds.get('Scr580G') + '|H=' + kIds.get('Scr580H'));

// --- Attendance (Passed) -> Grants ---
List<Course_Attendance__c> attIns = new List<Course_Attendance__c>();
Set<String> attKeys = new Set<String>();
for (Course_Attendance__c cand : [SELECT Id, Course_Date__c, Contact__c FROM Course_Attendance__c]) {
    attKeys.add(cand.Course_Date__c + '|' + cand.Contact__c);
}
for (String ln : new List<String>{'Scr580A', 'Scr580B', 'Scr580D', 'Scr580H'}) {
    String key = rT1 + '|' + kIds.get(ln);
    if (!attKeys.contains(key)) attIns.add(new Course_Attendance__c(Course_Date__c = rT1,
        Contact__c = kIds.get(ln), Attended__c = true, Result__c = 'Passed'));
}
if (!attKeys.contains(rT3 + '|' + kIds.get('Scr580C')))
    attIns.add(new Course_Attendance__c(Course_Date__c = rT3, Contact__c = kIds.get('Scr580C'),
        Attended__c = true, Result__c = 'Passed'));
if (!attKeys.contains(rT4 + '|' + kIds.get('Scr580G')))
    attIns.add(new Course_Attendance__c(Course_Date__c = rT4, Contact__c = kIds.get('Scr580G'),
        Attended__c = true, Result__c = 'Passed'));
if (!attIns.isEmpty()) insert attIns;

// --- Bookings: R-A Booked auf R-T2 (daempft), R-D Waiting auf R-T2
//     (daempft NICHT, Ruling 25265a) ---
List<Booking__c> bkhIns = new List<Booking__c>();
Set<String> bkhKeys = new Set<String>();
for (Booking__c cand : [SELECT Id, Contact__c, Course_Date__c, Status__c FROM Booking__c
                        WHERE Course_Date__c IN :new List<Id>{rT2}]) {
    bkhKeys.add(cand.Contact__c + '|' + cand.Course_Date__c + '|' + cand.Status__c);
}
if (!bkhKeys.contains(kIds.get('Scr580A') + '|' + rT2 + '|Booked'))
    bkhIns.add(new Booking__c(Contact__c = kIds.get('Scr580A'), Course_Date__c = rT2,
        Status__c = 'Booked'));
if (!bkhKeys.contains(kIds.get('Scr580D') + '|' + rT2 + '|Waiting'))
    bkhIns.add(new Booking__c(Contact__c = kIds.get('Scr580D'), Course_Date__c = rT2,
        Status__c = 'Waiting'));
if (!bkhIns.isEmpty()) insert bkhIns;

// --- Snapshots ---
for (String ln : new List<String>{'Scr580A', 'Scr580B', 'Scr580C', 'Scr580D', 'Scr580G', 'Scr580H'}) {
    List<Qualification__c> qs = [SELECT Id, Device_Model__c, Valid_Until__c, Expiration_Reminded__c
                                 FROM Qualification__c WHERE Contact__c = :kIds.get(ln)];
    String detail = '';
    for (Qualification__c q : qs) {
        detail += q.Device_Model__c + ':VU=' + q.Valid_Until__c + ':REM=' + q.Expiration_Reminded__c + ' ';
    }
    System.debug('580_VOR|' + ln + '|QUALS=' + qs.size() + '|' + detail);
}
System.debug('DONE580_SEED');