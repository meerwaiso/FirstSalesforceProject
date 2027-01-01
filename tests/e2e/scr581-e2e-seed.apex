// SCRUM-581 FIXTUR (Tester) -- Bekannte Zahlen fuer 2027-02.
// F1 'TEST-SCRUM581 F1 Kurs' Price 500, Modell X,
//   F-T1 2027-02-10 Cap 10, F-T2 2027-02-20 Cap 4.
// F-T1: 7 Booked + 1 Cancelled (Gebuehr 100 nicht erlassen + 50 erlassen),
//   Attendance: 1 No-Show (Attended=false), 1 Passed, 1 Failed.
// F-T2: 2 Booked, 1 No-Show.
// Erwartung getReport('2027-02'): fillByDate 0.7 / 0.5, Rollup 9/14,
// noShowCount 2, trainingRevenue 4500 (500 x 9), feeRevenue 100.
Id cliUser = UserInfo.getUserId();
Id prodX = [SELECT Id FROM Product2 WHERE Name = 'TEST-SCRUM578 Modell X' LIMIT 1].Id;

// --- Kurs (idempotent) ---
Course__c f1 = null;
for (Course__c cand : [SELECT Id FROM Course__c WHERE Title__c = 'TEST-SCRUM581 F1 Kurs' LIMIT 1]) {
    f1 = cand;
}
if (f1 == null) {
    f1 = new Course__c(Title__c = 'TEST-SCRUM581 F1 Kurs', Price__c = 500,
        Qualification_Valid_Months__c = 2);
    insert f1;
}

// --- CDM: Modell X ---
Set<String> dmKeys = new Set<String>();
for (Course_Device_Model__c cand : [SELECT Course__c, Product__c FROM Course_Device_Model__c
                                    WHERE Course__c = :f1.Id]) {
    dmKeys.add(cand.Course__c + '|' + cand.Product__c);
}
if (!dmKeys.contains(f1.Id + '|' + prodX)) {
    insert new Course_Device_Model__c(Course__c = f1.Id, Product__c = prodX);
}

// --- Junction VOR Trainer__c (574-G1) ---
Set<String> jkKeys = new Set<String>();
for (Course_Trainer__c cand : [SELECT Course__c, Trainer__c FROM Course_Trainer__c
                               WHERE Course__c = :f1.Id]) {
    jkKeys.add(cand.Course__c + '|' + cand.Trainer__c);
}
if (!jkKeys.contains(f1.Id + '|' + cliUser)) {
    insert new Course_Trainer__c(Course__c = f1.Id, Trainer__c = cliUser);
}

// --- Termine (fixe Feb-Daten) ---
Id fT1 = null;
Id fT2 = null;
for (Course_Date__c cand : [SELECT Id, Date__c FROM Course_Date__c WHERE Course__c = :f1.Id]) {
    if (cand.Date__c == Date.newInstance(2027, 2, 10)) fT1 = cand.Id;
    if (cand.Date__c == Date.newInstance(2027, 2, 20)) fT2 = cand.Id;
}
if (fT1 == null) {
    Course_Date__c t = new Course_Date__c(Course__c = f1.Id, Date__c = Date.newInstance(2027, 2, 10),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser);
    insert t;
    fT1 = t.Id;
}
if (fT2 == null) {
    Course_Date__c t2 = new Course_Date__c(Course__c = f1.Id, Date__c = Date.newInstance(2027, 2, 20),
        Location_Type__c = 'Own_Premises', Capacity__c = 4, Trainer__c = cliUser);
    insert t2;
    fT2 = t2.Id;
}
System.debug('581_TERMINE|T1=' + fT1 + '|T2=' + fT2);

// --- Kontakte (bestehend aus 578/580) ---
Map<String, Id> kIds = new Map<String, Id>();
for (Contact cand : [SELECT Id, LastName FROM Contact WHERE LastName IN
    ('Scr578A', 'Scr578B', 'Scr578C', 'Scr578D', 'Scr580A', 'Scr580B', 'Scr580C', 'Scr580D', 'Scr580G', 'Scr580H')]) {
    kIds.put(cand.LastName, cand.Id);
}
System.debug('581_KONTAKTE|' + kIds.size());

// --- Bookings: F-T1 7x Booked + 1x Cancelled; F-T2 2x Booked ---
Set<String> bkhKeys = new Set<String>();
for (Booking__c cand : [SELECT Contact__c, Course_Date__c, Status__c FROM Booking__c
                        WHERE Course_Date__c IN :new List<Id>{fT1, fT2}]) {
    bkhKeys.add(cand.Contact__c + '|' + cand.Course_Date__c + '|' + cand.Status__c);
}
List<Booking__c> bkhIns = new List<Booking__c>();
List<String> booked7 = new List<String>{'Scr578C', 'Scr580A', 'Scr580B', 'Scr580C', 'Scr580D', 'Scr580G', 'Scr580H'};
for (String ln : booked7) {
    String key = kIds.get(ln) + '|' + fT1 + '|Booked';
    if (!bkhKeys.contains(key)) bkhIns.add(new Booking__c(Contact__c = kIds.get(ln), Course_Date__c = fT1, Status__c = 'Booked'));
}
String cancelledKey = kIds.get('Scr578D') + '|' + fT1 + '|Cancelled';
Booking__c cancelledBkh = null;
if (!bkhKeys.contains(cancelledKey)) {
    cancelledBkh = new Booking__c(Contact__c = kIds.get('Scr578D'), Course_Date__c = fT1, Status__c = 'Cancelled');
    insert cancelledBkh;
} else {
    for (Booking__c cand : [SELECT Id FROM Booking__c WHERE Contact__c = :kIds.get('Scr578D')
                            AND Course_Date__c = :fT1 AND Status__c = 'Cancelled' LIMIT 1]) {
        cancelledBkh = cand;
    }
}
for (String ln : new List<String>{'Scr578A', 'Scr578B'}) {
    String key = kIds.get(ln) + '|' + fT2 + '|Booked';
    if (!bkhKeys.contains(key)) bkhIns.add(new Booking__c(Contact__c = kIds.get(ln), Course_Date__c = fT2, Status__c = 'Booked'));
}
if (!bkhIns.isEmpty()) insert bkhIns;
System.debug('581_BOOKINGS|neu=' + bkhIns.size() + '|cancelled=' + (cancelledBkh == null ? '-' : cancelledBkh.Id));

// --- Attendance: F-T1 1 No-Show + 1 Passed + 1 Failed; F-T2 1 No-Show ---
Set<String> attKeys = new Set<String>();
for (Course_Attendance__c cand : [SELECT Contact__c, Course_Date__c FROM Course_Attendance__c
                                  WHERE Course_Date__c IN :new List<Id>{fT1, fT2}]) {
    attKeys.add(cand.Contact__c + '|' + cand.Course_Date__c);
}
List<Course_Attendance__c> attIns = new List<Course_Attendance__c>();
if (!attKeys.contains(kIds.get('Scr580A') + '|' + fT1))
    attIns.add(new Course_Attendance__c(Contact__c = kIds.get('Scr580A'), Course_Date__c = fT1, Attended__c = false));
if (!attKeys.contains(kIds.get('Scr580B') + '|' + fT1))
    attIns.add(new Course_Attendance__c(Contact__c = kIds.get('Scr580B'), Course_Date__c = fT1,
        Attended__c = true, Result__c = 'Passed'));
if (!attKeys.contains(kIds.get('Scr580C') + '|' + fT1))
    attIns.add(new Course_Attendance__c(Contact__c = kIds.get('Scr580C'), Course_Date__c = fT1,
        Attended__c = true, Result__c = 'Failed'));
if (!attKeys.contains(kIds.get('Scr578A') + '|' + fT2))
    attIns.add(new Course_Attendance__c(Contact__c = kIds.get('Scr578A'), Course_Date__c = fT2, Attended__c = false));
if (!attIns.isEmpty()) insert attIns;
System.debug('581_ATTENDANCE|neu=' + attIns.size());

// --- Fees auf die Cancelled-Buchung: 100 nicht erlassen + 50 erlassen ---
if (cancelledBkh != null) {
    Set<String> feeKeys = new Set<String>();
    for (Cancellation_Fee__c cand : [SELECT Fee_Amount__c, Waived__c FROM Cancellation_Fee__c
                                     WHERE Booking__c = :cancelledBkh.Id]) {
        feeKeys.add(String.valueOf(cand.Fee_Amount__c) + '|' + cand.Waived__c);
    }
    List<Cancellation_Fee__c> feeIns = new List<Cancellation_Fee__c>();
    if (!feeKeys.contains('100|false'))
        feeIns.add(new Cancellation_Fee__c(Booking__c = cancelledBkh.Id, Course_Date__c = fT1,
            Fee_Amount__c = 100, Waived__c = false));
    if (!feeKeys.contains('50|true'))
        feeIns.add(new Cancellation_Fee__c(Booking__c = cancelledBkh.Id, Course_Date__c = fT1,
            Fee_Amount__c = 50, Waived__c = true, Waiver_Reason__c = 'Kulanz'));
    if (!feeIns.isEmpty()) insert feeIns;
    System.debug('581_FEES|neu=' + feeIns.size());
}
System.debug('DONE581_SEED');