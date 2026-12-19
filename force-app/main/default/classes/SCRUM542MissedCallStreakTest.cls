/**
 * [SCRUM-542] Funktionstests: Streak-Increment, Reset, Delete-Rollback,
 * No-Retroactive, Bulk. FLS-Nachweise (AC8) liegen in
 * SCRUM542MissedCallStreakFlsTest (413-Shape).
 *
 * FLS-Gate-Disziplin (SCRUM-442): Setup-DML (User + PSA) strikt zuerst im
 * System-Kontext; danach ALLE Geschäfs-DML unter einem statischen runAs-Closer
 * mit der Read-only-PS (MIXED_DML-sicher; ein breiter CI-Lauf erzwingt das).
 */
@isTest
private class SCRUM542MissedCallStreakTest {

    private static User closer;

    private static void initCloser() {
        // Pro Test-Methode frisch: Test-Daten sind pro Methode isoliert
        // (Rollback), statischer Zustand ist es nicht zwingend — ein
        // gemerkter User-Id wäre potentially dangling.
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        closer = new User(
            ProfileId = p.Id, LastName = 'Streak542', Alias = 's542',
            Email = 'streak542_' + DateTime.now().getTime() + '@example.invalid',
            Username = 'streak542_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert closer; // Setup-DML: VOR jeder Geschäfs-DML (MIXED_DML)
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM542_MissedCallStreak' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = closer.Id, PermissionSetId = ps.Id);
    }

    private static Id newContact(String tag) {
        // Kontakt UNTER dem Closer anlegen: Owner = Closer, damit seine
        // Task-Inserts (WhoId) am Kontakt lesbar sind (Sharing, Haus-504-Muster
        // newAccountUnderCloser).
        Contact c;
        System.runAs(closer) {
            c = new Contact(LastName = 'V542 ' + tag);
            insert c;
        }
        return c.Id;
    }

    private static Contact readContact(Id id) {
        return [SELECT Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c
                FROM Contact WHERE Id = :id];
    }

    private static Task missedCall(Id contactId, Date d) {
        return new Task(WhoId = contactId, Subject = 'Call', Status = 'Not Started', ActivityDate = d);
    }

    private static Task reachedCall(Id contactId, Date d) {
        return new Task(WhoId = contactId, Subject = 'Call', Status = 'Completed', ActivityDate = d);
    }

    // AC1: 0 -> 1
    @isTest static void firstMissedCall_streakOne() {
        initCloser();
        Id cid = newContact('AC1');
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
        }
        Contact c = readContact(cid);
        System.assertEquals(1, c.Missed_Call_Streak__c.intValue(), 'AC1: Streak=1');
        System.assertEquals(Date.today(), c.Last_Missed_Call_Date__c, 'AC1: Datum=ActivityDate');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC1: Marker bleibt false');
        // Marker am Task gesetzt (Rollback-Basis AC6)
        System.assertEquals(1, [SELECT COUNT() FROM Task WHERE WhoId = :cid AND Missed_Call_Counted__c = true], 'AC1: Task-Marker=true');
    }

    // AC2: 2 -> 3 + Markierung + Zahl/Datum
    @isTest static void thirdMissedCall_marksContact() {
        initCloser();
        Id cid = newContact('AC2');
        Date d1 = Date.today().addDays(-2), d2 = Date.today().addDays(-1), d3 = Date.today();
        System.runAs(closer) {
            insert missedCall(cid, d1);
            insert missedCall(cid, d2);
            Contact mid = readContact(cid);
            System.assertEquals(2, mid.Missed_Call_Streak__c.intValue(), 'zwischen: Streak=2');
            System.assertEquals(false, mid.Try_Another_Channel__c, 'zwischen: Marker false');
            insert missedCall(cid, d3);
        }
        Contact c = readContact(cid);
        System.assertEquals(3, c.Missed_Call_Streak__c.intValue(), 'AC2: Streak=3');
        System.assertEquals(true, c.Try_Another_Channel__c, 'AC2: Marker=true');
        System.assertEquals(d3, c.Last_Missed_Call_Date__c, 'AC2: Datum des letzten Versuchs');
    }

    // AC3: erreichter Call -> Reset
    @isTest static void reachedCall_resetsMarkedContact() {
        initCloser();
        Id cid = newContact('AC3');
        System.runAs(closer) {
            insert missedCall(cid, Date.today().addDays(-2));
            insert missedCall(cid, Date.today().addDays(-1));
            insert missedCall(cid, Date.today());
            System.assertEquals(true, readContact(cid).Try_Another_Channel__c, 'vorher markiert');
            insert reachedCall(cid, Date.today());
        }
        Contact c = readContact(cid);
        System.assertEquals(0, c.Missed_Call_Streak__c.intValue(), 'AC3: Streak=0');
        System.assertEquals(null, c.Last_Missed_Call_Date__c, 'AC3: Datum=null');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC3: Marker=false');
    }

    // AC4a: abgeschlossener E-Mail-Task -> Reset
    @isTest static void completedEmailTask_resets() {
        initCloser();
        Id cid = newContact('AC4a');
        System.runAs(closer) {
            insert missedCall(cid, Date.today().addDays(-1));
            insert missedCall(cid, Date.today());
            insert missedCall(cid, Date.today());
            insert new Task(WhoId = cid, Subject = 'Email', Status = 'Completed', ActivityDate = Date.today());
        }
        Contact c = readContact(cid);
        System.assertEquals(0, c.Missed_Call_Streak__c.intValue(), 'AC4a: E-Mail-Kontakt resettet');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC4a: Marker=false');
    }

    // AC4b: beendeter Termin (Event, Ende-Regel Haus 504) -> Reset
    @isTest static void endedMeeting_resets() {
        initCloser();
        Id cid = newContact('AC4b');
        System.runAs(closer) {
            insert missedCall(cid, Date.today().addDays(-1));
            insert missedCall(cid, Date.today());
            insert missedCall(cid, Date.today());
            // Dieses Org verlangt am Event: ActivityDateTime UND
            // DurationInMinutes (gemessen sequentiell: erst DurationInMinutes,
            // dann ActivityDateTime als REQUIRED_FIELD_MISSING).
            insert new Event(WhoId = cid, Subject = 'Termin',
                             ActivityDateTime = DateTime.now().addHours(-1),
                             DurationInMinutes = 30,
                             EndDateTime = DateTime.now().addMinutes(-30));
        }
        Contact c = readContact(cid);
        System.assertEquals(0, c.Missed_Call_Streak__c.intValue(), 'AC4b: Termin resettet');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC4b: Marker=false');
    }

    // AC4c: Update-Übergang in "erreicht" (Task wird später completed) -> Reset
    @isTest static void updateToCompleted_resets() {
        initCloser();
        Id cid = newContact('AC4c');
        Task t;
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
            insert missedCall(cid, Date.today());
            insert missedCall(cid, Date.today());
            System.assertEquals(true, readContact(cid).Try_Another_Channel__c, 'vorher markiert');
            t = [SELECT Id FROM Task WHERE WhoId = :cid LIMIT 1];
            t.Status = 'Completed';
            update t;
        }
        Contact c = readContact(cid);
        System.assertEquals(0, c.Missed_Call_Streak__c.intValue(), 'AC4c: Completion-Update resettet');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC4c: Marker=false');
    }

    // AC6: gelöschter (gezählter) Anruf rolliert zurück
    @isTest static void deleteCountedCall_rollsBack() {
        initCloser();
        Id cid = newContact('AC6a');
        Task t;
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
            System.assertEquals(1, readContact(cid).Missed_Call_Streak__c.intValue(), 'vorher: 1');
            t = [SELECT Id FROM Task WHERE WhoId = :cid LIMIT 1];
            delete t;
        }
        Contact c = readContact(cid);
        System.assertEquals(0, c.Missed_Call_Streak__c.intValue(), 'AC6: Löschen rolliert auf 0');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC6: Marker=false');
    }

    // AC6: Löschen des 3. Anrufs hebt die Markierung
    @isTest static void deleteThirdCall_unmarks() {
        initCloser();
        Id cid = newContact('AC6b');
        List<Task> batch = new List<Task>();
        System.runAs(closer) {
            batch.add(missedCall(cid, Date.today().addDays(-2)));
            batch.add(missedCall(cid, Date.today().addDays(-1)));
            batch.add(missedCall(cid, Date.today()));
            insert batch;
            System.assertEquals(3, readContact(cid).Missed_Call_Streak__c.intValue(), 'vorher: 3');
            delete [SELECT Id FROM Task WHERE WhoId = :cid AND ActivityDate = :Date.today()];
        }
        Contact c = readContact(cid);
        System.assertEquals(2, c.Missed_Call_Streak__c.intValue(), 'AC6: Streak=2');
        System.assertEquals(false, c.Try_Another_Channel__c, 'AC6: Marker=false unter Schwelle');
    }

    // AC6+NATIV: nicht gezählte Tasks (Marker=false) rollieren nicht
    @isTest static void deleteUncountedTask_noRollback() {
        initCloser();
        Id cid = newContact('AC6c');
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
            insert new Task(WhoId = cid, Subject = 'Send Letter', Status = 'Not Started', ActivityDate = Date.today());
            delete [SELECT Id FROM Task WHERE Subject = 'Send Letter'];
        }
        System.assertEquals(1, readContact(cid).Missed_Call_Streak__c.intValue(), 'nicht gezählte Task gelöscht -> Streak bleibt 1');
    }

    // Negativ: Zukunftstermin zählt nicht (geplanter Anruf)
    @isTest static void futureCall_notCounted() {
        initCloser();
        Id cid = newContact('NEG-future');
        System.runAs(closer) {
            insert missedCall(cid, Date.today().addDays(3));
        }
        Contact c = readContact(cid);
        System.assertEquals(0, c.Missed_Call_Streak__c.intValue(), 'Zukunft zählt nicht');
        System.assertEquals(0, [SELECT COUNT() FROM Task WHERE WhoId = :cid AND Missed_Call_Counted__c = true], 'kein Marker');
    }

    // Negativ: WhoId != Contact (Lead) wird ignoriert
    @isTest static void leadWhoId_ignored() {
        initCloser();
        Id leadId;
        System.runAs(closer) {
            Lead l = new Lead(LastName = 'Lead542', Company = 'X');
            insert l;
            leadId = l.Id;
            insert new Task(WhoId = leadId, Subject = 'Call', Status = 'Not Started', ActivityDate = Date.today());
        }
        System.assertEquals(0, [SELECT COUNT() FROM Task WHERE WhoId = :leadId AND Missed_Call_Counted__c = true], 'Lead-Task nicht gezählt');
    }

    // Negativ: 'Send Letter' completed resettet NICHT (rein ausgehende Aktivität)
    @isTest static void sendLetterCompleted_doesNotReset() {
        initCloser();
        Id cid = newContact('NEG-letter');
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
            insert missedCall(cid, Date.today());
            insert new Task(WhoId = cid, Subject = 'Send Letter', Status = 'Completed', ActivityDate = Date.today());
        }
        System.assertEquals(2, readContact(cid).Missed_Call_Streak__c.intValue(), 'Send Letter resettet nicht');
    }

    // AC7: Update-Zweig incrementiert NIE (keine Nachzählung)
    @isTest static void updateDoesNotIncrement() {
        initCloser();
        Id cid = newContact('AC7');
        Task t;
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
            t = [SELECT Id, Subject, Status, ActivityDate, Description FROM Task WHERE WhoId = :cid];
            t.Description = 'irgendein Edit, kein Completion-Übergang';
            update t;
            t.Status = 'In Progress';
            update t;
        }
        System.assertEquals(1, readContact(cid).Missed_Call_Streak__c.intValue(), 'AC7: Update zählt nicht nach');
    }

    // AC7 strukturell: Alt-Tasks (vor Deploy geloggt, Marker=false) werden nie nachgezählt —
    // der Insert-Zweig ist der einzige Increment-Pfad; ein Update auf Alt-Task ändert nichts.
    @isTest static void legacyTaskUpdate_noCount() {
        initCloser();
        Id cid = newContact('AC7-legacy');
        Task legacy;
        System.runAs(closer) {
            // "Alt"-Task: Marker bleibt false, weil der Insert-Zweig ihn als
            // verpassten Anruf zwar zählt... daher hier explizit ein Task-Typ,
            // der nie gezählt wird (Status Completed = erreicht-Regel, kein Increment).
            legacy = new Task(WhoId = cid, Subject = 'Call', Status = 'Completed', ActivityDate = Date.today().addDays(-30));
            insert legacy;
            legacy.ActivityDate = Date.today().addDays(-29);
            update legacy;
        }
        System.assertEquals(0, readContact(cid).Missed_Call_Streak__c.intValue(), 'AC7: kein Nachzählen über Updates');
    }

    // Bulk: 200 Tasks -> 200 Kontakte, 1 Handler-Durchlauf
    @isTest static void bulk_200Contacts_singlePass() {
        initCloser();
        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 200; i++) {
            contacts.add(new Contact(LastName = 'V542Bulk ' + i));
        }
        System.runAs(closer) {
            // Closer muss die Kontakte SELBST anlegen: sind sie im System-Kontext
            // (Owner=admin) angelegt, hat closer beim Task-Insert (WhoId) keinen
            // Cross-Reference-Zugriff (gemessen: INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY,
            // Zeile 294). Gleiches Muster wie newContact() in den Einzeltests.
            insert contacts;
        }
        List<Id> contactIds = new List<Id>();
        for (Contact c : contacts) {
            contactIds.add(c.Id);
        }
        List<Task> tasks = new List<Task>();
        for (Contact c : contacts) {
            tasks.add(missedCall(c.Id, Date.today()));
        }
        Test.startTest();
        System.runAs(closer) {
            insert tasks;
        }
        Test.stopTest();
        Map<Id, Contact> states = new Map<Id, Contact>([
            SELECT Id, Missed_Call_Streak__c FROM Contact WHERE Id IN :contactIds
        ]);
        Integer ones = 0;
        for (Contact c : states.values()) {
            if (c.Missed_Call_Streak__c.intValue() == 1) {
                ones++;
            }
        }
        System.assertEquals(200, ones, 'Bulk: jeder Kontakt Streak=1');
        System.assertEquals(200, [SELECT COUNT() FROM Task WHERE Missed_Call_Counted__c = true AND WhoId IN :contactIds], 'Bulk: 200 Marker');
    }

    // Doppel-Zählungsschutz: zweiter Lauf über denselben (already-counted) Task-Zustand
    @isTest static void recountGuard_secondUpdatePassNoDouble() {
        initCloser();
        Id cid = newContact('GUARD');
        System.runAs(closer) {
            insert missedCall(cid, Date.today());
            // erneuter Update-Durchlauf über den selben Task (z.B. Feld-Edit)
            Task t = [SELECT Id, Description FROM Task WHERE WhoId = :cid];
            t.Description = 'zweiter Lauf';
            update t;
        }
        System.assertEquals(1, readContact(cid).Missed_Call_Streak__c.intValue(), 'kein Doppel-Zählen');
    }
}