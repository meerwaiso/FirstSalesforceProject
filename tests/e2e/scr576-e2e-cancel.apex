// SCRUM-576 E2E-Cancel (Tester) — stoesst die Fee-Logik live an:
// 1. S1-S6 stornieren (Grund im selben Save wie Status=Cancelled)
// 2. Policy Free_Threshold 10 -> 15 (AC2: wirkt nur auf kuenftige Stornos)
// 3. S7 stornieren (N=12: alt free, jetzt half 200, Snapshot muss 15 sein)
// 4. Policy zurueck auf 10 (Org bleibt im Default-Zustand)
// 5. Waiver-Test an S4-Fee: ohne Grund -> VR-Fehler; mit Grund -> gespeichert,
//    Manager-Autoset, Betrag wird NICHT genullt
// 6. Read-back aller 7 Fees als FEE|-Zeilen fuer Python-Assert.
// Reihenfolge ist verbindlich: S7 muss NACH dem Policy-Wechsel storniert werden.

Map<String, Id> bookingBySzenario = new Map<String, Id>();
Map<String, Id> dateBySzenario = new Map<String, Id>();
for (Course_Date__c d : [SELECT Id, Date__c FROM Course_Date__c
                         WHERE Course__c = (SELECT Id FROM Course__c
                                            WHERE Title__c = 'TEST-SCRUM576 E2E Kurs')]) {
    dateBySzenario.put(String.valueOf(d.Date__c), d.Id);
}
for (Booking__c b : [SELECT Id, Course_Date__c, Contact__r.LastName FROM Booking__c
                     WHERE Course_Date__c IN :dateBySzenario.values()]) {
    String ln = b.Contact__r.LastName;
    if (ln != null && ln.startsWith('Scr576')) {
        bookingBySzenario.put(ln.substring(6), b.Id);
    }
}
System.debug('CANCEL576 bookedings=' + bookingBySzenario.size());

// --- 1. S1-S6 stornieren ---
List<String> stornoreihen = new List<String>{'S1', 'S2', 'S3', 'S4', 'S5', 'S6'};
Map<String, String> grunde = new Map<String, String>{
    'S1' => 'Customer', 'S2' => 'Customer', 'S3' => 'Customer',
    'S4' => 'Customer', 'S5' => 'Company', 'S6' => 'Substitution'
};
for (String s : stornoreihen) {
    Id bid = bookingBySzenario.get(s);
    if (bid == null) { System.debug('CANCEL576 FEHLT ' + s); continue; }
    Booking__c b = [SELECT Id, Status__c FROM Booking__c WHERE Id = :bid];
    if (b.Status__c == 'Cancelled') {
        System.debug('CANCEL576 ' + s + ' bereits Cancelled');
        continue;
    }
    b.Status__c = 'Cancelled';
    b.Cancellation_Reason__c = grunde.get(s);
    update b; // after-update-Trigger erzeugt die Fee (SYSTEM_MODE)
    System.debug('CANCEL576 ' + s + ' storniert Grund=' + grunde.get(s));
}

// --- 2. Policy Aendern (Management-PS: Edit + modifyAll auf Private OWD) ---
Training_Fee_Policy__c pol = [SELECT Id, Free_Threshold_Working_Days__c
                              FROM Training_Fee_Policy__c LIMIT 1];
System.debug('POLICY576 vorher free=' + pol.Free_Threshold_Working_Days__c);
pol.Free_Threshold_Working_Days__c = 15;
update pol;
System.debug('POLICY576 geaendert free=15');

// --- 3. S7 stornieren (unter neuer Policy) ---
Id bid7 = bookingBySzenario.get('S7');
if (bid7 != null) {
    Booking__c b7 = [SELECT Id, Status__c FROM Booking__c WHERE Id = :bid7];
    if (b7.Status__c != 'Cancelled') {
        b7.Status__c = 'Cancelled';
        b7.Cancellation_Reason__c = 'Customer';
        update b7;
        System.debug('CANCEL576 S7 storniert (nach Policy-Wechsel)');
    } else {
        System.debug('CANCEL576 S7 bereits Cancelled');
    }
}

// --- 4. Policy zurueck ---
pol = [SELECT Id, Free_Threshold_Working_Days__c FROM Training_Fee_Policy__c LIMIT 1];
pol.Free_Threshold_Working_Days__c = 10;
update pol;
System.debug('POLICY576 zurueck free=10');

// --- 5. Waiver-Test an S4-Fee ---
System.debug('CLI_USER|' + UserInfo.getUserId());
Id feeS4 = null;
for (Cancellation_Fee__c f : [SELECT Id FROM Cancellation_Fee__c
                              WHERE Booking__c = :bookingBySzenario.get('S4')]) {
    feeS4 = f.Id; break;
}
if (feeS4 != null) {
    // 5a. Ohne Grund -> Validation Rule muss ablehnen.
    Boolean blocked = false;
    String msg = '';
    try {
        update new Cancellation_Fee__c(Id = feeS4, Waived__c = true);
    } catch (DmlException e) {
        blocked = true;
        msg = e.getMessage();
    }
    System.debug('WAIVER_NO_REASON|' + (blocked ? 'BLOCKED' : 'NICHT_BLOCKIERT') + '|' + msg);
    // 5b. Mit Grund -> gespeichert, Manager Autoset, Betrag bleibt.
    if (blocked) {
        update new Cancellation_Fee__c(Id = feeS4, Waived__c = true,
                                       Waiver_Reason__c = 'E2E Waiver Grund Tester 576');
        System.debug('WAIVER_WITH_REASON|SAVED');
    }
} else {
    System.debug('WAIVER576 FEE_S4_FEHLT');
}

// --- 6. Read-back aller Fees ---
for (Cancellation_Fee__c f : [SELECT Booking__r.Contact__r.LastName, Cancellation_Reason__c,
                                     Remaining_Working_Days__c, Fee_Amount__c,
                                     Policy_Free_Threshold__c, Policy_Half_Threshold__c,
                                     Policy_Half_Percent__c, Policy_Full_Percent__c,
                                     Base_Price__c, Waived__c, Waiver_Reason__c,
                                     Waiver_Manager__c
                              FROM Cancellation_Fee__c
                              WHERE Booking__r.Contact__r.LastName != null
                                AND Booking__r.Contact__r.LastName.startsWith('Scr576')]) {
    String s = f.Booking__r.Contact__r.LastName.substring(6);
    System.debug('FEE|' + s
        + '|' + f.Cancellation_Reason__c
        + '|' + f.Remaining_Working_Days__c
        + '|' + f.Fee_Amount__c
        + '|' + f.Policy_Free_Threshold__c
        + '|' + f.Policy_Half_Threshold__c
        + '|' + f.Policy_Half_Percent__c
        + '|' + f.Policy_Full_Percent__c
        + '|' + f.Base_Price__c
        + '|' + f.Waived__c
        + '|' + (f.Waiver_Reason__c == null ? '' : f.Waiver_Reason__c.length())
        + '|' + (f.Waiver_Manager__c == null ? '' : f.Waiver_Manager__c));
}
System.debug('DONE576');