// SCRUM-577 E2E-Kaskade (Tester) -- loest die Viability-Absage live aus:
// 1. C1 Decision Open -> Cancelled (CLI-User = Course-Owner, Guard-Pfad Owner)
// 2. Terminal-Guards an C1: Capacity-Edit + Decision zurueck -> addError erwartet
// 3. Held-Roundtrip an B2 (Open -> Held -> Open)
// 4. Read-back: alte Buchungen, Fees, Rebook-Zuordnungen als OUTPUT|-Zeilen.
// Erwartung (Python-Assert): 5x Cancelled+Company, 5x Fee Company/0 EUR,
// Rebook A,B -> C2 (cap 2), C,D,E -> C3 (cap 3, Ueberlauf), Status Booked,
// Rebooking_Of__c gesetzt.
Map<String, Id> byKey = new Map<String, Id>();
Course__c kursB = [SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM577 Rebook Kurs' LIMIT 1];
for (Course_Date__c d : [SELECT Id, Date__c, Capacity__c FROM Course_Date__c WHERE Course__c = :kursB.Id]) {
    byKey.put(String.valueOf(d.Date__c) + '|' + String.valueOf(d.Capacity__c.intValue()), d.Id);
}
Id c1 = byKey.get('2027-01-20|3');
Id c2 = byKey.get('2027-01-25|2');
Id c3 = byKey.get('2027-01-31|3');
Course__c kursA = [SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM577 Batch Kurs' LIMIT 1];
Id b2 = null;
for (Course_Date__c d : [SELECT Id, Capacity__c FROM Course_Date__c
                         WHERE Course__c = :kursA.Id AND Capacity__c = 8]) {
    b2 = d.Id; break;
}

// --- 1. Kaskade ausloesen (Owner-Pfad, Guard: resolved owner = CLI-User) ---
Course_Date__c c1rec = [SELECT Id, Decision__c FROM Course_Date__c WHERE Id = :c1];
System.debug('C1_DECISION_VORHER=' + c1rec.Decision__c);
c1rec.Decision__c = 'Cancelled';
update c1rec; // after-update-Trigger -> DateCancellationService.cascade
System.debug('C1_CANCELLED_SET');

// --- 2. Terminal-Guards an C1 ---
Boolean capBlocked = false;
String capMsg = '';
try {
    update new Course_Date__c(Id = c1, Capacity__c = 4);
} catch (DmlException e) {
    capBlocked = true;
    capMsg = e.getMessage();
}
System.debug('TERMINAL_CAPACITY|' + (capBlocked ? 'BLOCKED' : 'NICHT_BLOCKIERT') + '|' + capMsg);
Boolean decBlocked = false;
String decMsg = '';
try {
    update new Course_Date__c(Id = c1, Decision__c = 'Open');
} catch (DmlException e) {
    decBlocked = true;
    decMsg = e.getMessage();
}
System.debug('TERMINAL_DECISION|' + (decBlocked ? 'BLOCKED' : 'NICHT_BLOCKIERT') + '|' + decMsg);

// --- 3. Held-Roundtrip an B2 (nicht cancelled) ---
Course_Date__c b2rec = [SELECT Id, Decision__c FROM Course_Date__c WHERE Id = :b2];
b2rec.Decision__c = 'Held';
update b2rec;
System.debug('B2_HELD_OK');
b2rec = [SELECT Id, Decision__c FROM Course_Date__c WHERE Id = :b2];
b2rec.Decision__c = 'Open';
update b2rec;
System.debug('B2_OPEN_OK');

// --- 4. Read-back ---
// Alte Buchungen auf C1:
for (Booking__c b : [SELECT Contact__r.LastName, Status__c, Cancellation_Reason__c
                     FROM Booking__c WHERE Course_Date__c = :c1]) {
    String ln = b.Contact__r == null ? '' : b.Contact__r.LastName;
    if (ln.startsWith('Scr577')) {
        System.debug('OLD|' + ln + '|' + b.Status__c + '|' + b.Cancellation_Reason__c);
    }
}
// Fees der alten Buchungen (Company -> 0 EUR):
for (Cancellation_Fee__c f : [SELECT Booking__r.Contact__r.LastName, Cancellation_Reason__c,
                                     Fee_Amount__c, Base_Price__c
                              FROM Cancellation_Fee__c
                              WHERE Course_Date__c = :c1]) {
    String ln = f.Booking__r == null || f.Booking__r.Contact__r == null
        ? '' : f.Booking__r.Contact__r.LastName;
    if (ln.startsWith('Scr577')) {
        System.debug('FEE|' + ln + '|' + f.Cancellation_Reason__c + '|' + f.Fee_Amount__c
            + '|' + f.Base_Price__c);
    }
}
// Rebook-Buchungen auf C2/C3:
for (Booking__c b : [SELECT Contact__r.LastName, Status__c, Rebooking_Of__c, Course_Date__c
                     FROM Booking__c
                     WHERE Course_Date__c IN :new List<Id>{c2, c3}]) {
    String ln = b.Contact__r == null ? '' : b.Contact__r.LastName;
    if (ln.startsWith('Scr577')) {
        String ziel = b.Course_Date__c == c2 ? 'C2' : 'C3';
        System.debug('REBOOK|' + ln + '|' + ziel + '|' + b.Status__c + '|'
            + (b.Rebooking_Of__c == null ? 'KEIN_LINK' : 'LINK_GESETZT'));
    }
}
System.debug('DONE577');