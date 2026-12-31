// SCRUM-578 E2E-Seed (Tester) -- idempotent.
// Termine auf UNTERSCHIEDLICHEN Tagen: 574-G2 (Doppelbelegung gleicher
// Trainer pro Tag) verbietet T1/T2 am gleichen Datum.
Id cliUser = UserInfo.getUserId();
Id otherUser = '005WU000017tBhRYAU'; // Meerwais Osmani (stabil, Org-Readback 31.12.)

// --- Accounts: A (Owner = Meerwais), B (Owner = CLI) ---
Account a = null;
Account b = null;
for (Account cand : [SELECT Id, Name FROM Account WHERE Name LIKE 'TEST-SCRUM578%']) {
    if (cand.Name == 'TEST-SCRUM578 Firma A') a = cand;
    if (cand.Name == 'TEST-SCRUM578 Firma B') b = cand;
}
if (a == null) {
    a = new Account(Name = 'TEST-SCRUM578 Firma A', OwnerId = otherUser);
    insert a;
}
if (b == null) {
    b = new Account(Name = 'TEST-SCRUM578 Firma B', OwnerId = cliUser);
    insert b;
}

// --- Produkte (Geraetemodelle) ---
Map<String, Id> prodIds = new Map<String, Id>();
for (Product2 cand : [SELECT Id, Name FROM Product2 WHERE Name LIKE 'TEST-SCRUM578%']) {
    prodIds.put(cand.Name, cand.Id);
}
if (!prodIds.containsKey('TEST-SCRUM578 Modell X')) {
    Product2 p = new Product2(Name = 'TEST-SCRUM578 Modell X', IsActive = true);
    insert p;
    prodIds.put(p.Name, p.Id);
}
if (!prodIds.containsKey('TEST-SCRUM578 Modell Y')) {
    Product2 p = new Product2(Name = 'TEST-SCRUM578 Modell Y', IsActive = true);
    insert p;
    prodIds.put(p.Name, p.Id);
}

// --- Kurse: E1 (12 Monate), E2 (Never_Expires) ---
Course__c e1 = null;
Course__c e2 = null;
for (Course__c cand : [SELECT Id, Title__c FROM Course__c WHERE Title__c LIKE 'TEST-SCRUM578%']) {
    if (cand.Title__c == 'TEST-SCRUM578 E1 Kurs') e1 = cand;
    if (cand.Title__c == 'TEST-SCRUM578 E2 Never Kurs') e2 = cand;
}
if (e1 == null) {
    e1 = new Course__c(Title__c = 'TEST-SCRUM578 E1 Kurs', Price__c = 300,
        Qualification_Valid_Months__c = 12);
    insert e1;
}
if (e2 == null) {
    e2 = new Course__c(Title__c = 'TEST-SCRUM578 E2 Never Kurs', Price__c = 300,
        Qualification_Never_Expires__c = true);
    insert e2;
}

// --- Geraetemodelle je Kurs: E1 -> X+Y, E2 -> X ---
Set<String> dmKeys = new Set<String>();
for (Course_Device_Model__c cand : [SELECT Id, Course__c, Product__c FROM Course_Device_Model__c
                                    WHERE Course__c IN :new List<Id>{e1.Id, e2.Id}]) {
    dmKeys.add(cand.Course__c + '|' + cand.Product__c);
}
List<Course_Device_Model__c> neuDm = new List<Course_Device_Model__c>();
if (!dmKeys.contains(e1.Id + '|' + prodIds.get('TEST-SCRUM578 Modell X'))) {
    neuDm.add(new Course_Device_Model__c(Course__c = e1.Id, Product__c = prodIds.get('TEST-SCRUM578 Modell X')));
}
if (!dmKeys.contains(e1.Id + '|' + prodIds.get('TEST-SCRUM578 Modell Y'))) {
    neuDm.add(new Course_Device_Model__c(Course__c = e1.Id, Product__c = prodIds.get('TEST-SCRUM578 Modell Y')));
}
if (!dmKeys.contains(e2.Id + '|' + prodIds.get('TEST-SCRUM578 Modell X'))) {
    neuDm.add(new Course_Device_Model__c(Course__c = e2.Id, Product__c = prodIds.get('TEST-SCRUM578 Modell X')));
}
if (!neuDm.isEmpty()) insert neuDm;

// --- Junction VOR Trainer__c-Setzung (574-G1) ---
Set<String> jkKeys = new Set<String>();
for (Course_Trainer__c cand : [SELECT Id, Course__c, Trainer__c FROM Course_Trainer__c
                               WHERE Course__c IN :new List<Id>{e1.Id, e2.Id}]) {
    jkKeys.add(cand.Course__c + '|' + cand.Trainer__c);
}
List<Course_Trainer__c> neuJk = new List<Course_Trainer__c>();
if (!jkKeys.contains(e1.Id + '|' + cliUser)) {
    neuJk.add(new Course_Trainer__c(Course__c = e1.Id, Trainer__c = cliUser));
}
if (!jkKeys.contains(e2.Id + '|' + cliUser)) {
    neuJk.add(new Course_Trainer__c(Course__c = e2.Id, Trainer__c = cliUser));
}
if (!neuJk.isEmpty()) insert neuJk;

// --- Termine: T1 (E1, +1), T2 (E2, +2), T3 (E1, +3) -- getrennte Tage (574-G2) ---
Map<String, Id> terminIds = new Map<String, Id>();
for (Course_Date__c cand : [SELECT Id, Date__c, Course__c FROM Course_Date__c
                            WHERE Course__c IN :new List<Id>{e1.Id, e2.Id}]) {
    terminIds.put(cand.Course__c + '|' + String.valueOf(cand.Date__c), cand.Id);
}
List<Course_Date__c> neuT = new List<Course_Date__c>();
String t1Key = e1.Id + '|' + String.valueOf(Date.today().addDays(1));
String t2Key = e2.Id + '|' + String.valueOf(Date.today().addDays(2));
String t3Key = e1.Id + '|' + String.valueOf(Date.today().addDays(3));
if (!terminIds.containsKey(t1Key)) {
    neuT.add(new Course_Date__c(Course__c = e1.Id, Date__c = Date.today().addDays(1),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
}
if (!terminIds.containsKey(t2Key)) {
    neuT.add(new Course_Date__c(Course__c = e2.Id, Date__c = Date.today().addDays(2),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
}
if (!terminIds.containsKey(t3Key)) {
    neuT.add(new Course_Date__c(Course__c = e1.Id, Date__c = Date.today().addDays(3),
        Location_Type__c = 'Own_Premises', Capacity__c = 10, Trainer__c = cliUser));
}
if (!neuT.isEmpty()) insert neuT; // Junction existiert bereits (G1)
for (Course_Date__c cand : [SELECT Id, Date__c, Course__c FROM Course_Date__c
                            WHERE Course__c IN :new List<Id>{e1.Id, e2.Id}]) {
    terminIds.put(cand.Course__c + '|' + String.valueOf(cand.Date__c), cand.Id);
}
System.debug('SEED578_T1=' + terminIds.get(t1Key));
System.debug('SEED578_T2=' + terminIds.get(t2Key));
System.debug('SEED578_T3=' + terminIds.get(t3Key));

// --- Kontakte: C1/C2 auf A, C3 auf B ---
Map<String, Id> kontaktIds = new Map<String, Id>();
List<List<String>> kSpec = new List<List<String>>{
    new List<String>{'A', 'Scr578A'}, new List<String>{'A', 'Scr578B'}, new List<String>{'B', 'Scr578C'}
};
for (List<String> spec : kSpec) {
    Account ziel = spec.get(0) == 'A' ? a : b;
    String ln = spec.get(1);
    Contact vorhanden = null;
    for (Contact cand : [SELECT Id, LastName FROM Contact WHERE AccountId = :ziel.Id]) {
        if (cand.LastName == ln) { vorhanden = cand; break; }
    }
    if (vorhanden == null) {
        vorhanden = new Contact(LastName = ln, FirstName = 'Person' + ln.substring(5),
            AccountId = ziel.Id, Email = ln.toLowerCase() + '@example.invalid');
        insert vorhanden;
    }
    kontaktIds.put(ln, vorhanden.Id);
}
System.debug('SEED578_OK accA=' + a.Id + ' accB=' + b.Id + ' e1=' + e1.Id + ' e2=' + e2.Id
    + ' c1=' + kontaktIds.get('Scr578A'));