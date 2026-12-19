/**
 * [SCRUM-504] Handler/Trigger/Rebuilder/Scheduler + AC9-Governor-Bounds.
 *
 * Fixture-Regeln (Haus SCRUM-442 Cause B / 418 / 483):
 * - User + PermissionSetAssignment werden im System-Kontext STRIKT VOR jeder
 *   Business-DML angelegt („a User cannot grant himself a PSA").
 * - Jede DML/SOQL, die die neuen Felder berührt, läuft unter DEMSELBEN
 *   runAs-User („one static closer") — CI RunLocalTests wirft sonst MIXED_DML
 *   und die Prod-Check-only-Validierung meldet neue Felder als inaccessible
 *   für den ausführenden User.
 * - Der Fixture-User traegt SCRUM504_LastContact (Read) + _System (Edit):
 *   Haus-Messung 436/437 — ein Trigger-Write wird von editable=false NICHT
 *   abgedeckt.
 */
@isTest
private class SCRUM504LastContactTest {

    private static User closer = null;

    private static void initCloser(String tag) {
        closer = SCRUM504TestFixtures.rollupUser(tag);
    }

    private static Account newAccountUnderCloser(String name) {
        Account a = new Account(Name = name);
        System.runAs(closer) { insert a; }
        return a;
    }

    private static Id insertCall(Id accountId, Date d, String status) {
        Task t = new Task(WhatId = accountId, ActivityDate = d, Subject = 'Call', Status = status);
        System.runAs(closer) { insert t; }
        return t.Id;
    }

    private static Id insertEmail(Id accountId, Date d) {
        Task t = new Task(WhatId = accountId, ActivityDate = d, Subject = 'Email', Status = 'Completed');
        System.runAs(closer) { insert t; }
        return t.Id;
    }

    private static Id insertMeeting(Id accountId, Date activityDate, DateTime endDt) {
        // DurationInMinutes ist Pflicht bei Event-Insert in dieser Org
        // (REQUIRED_FIELD_MISSING, gemessen 2026-12-05).
        // Zeit-Dreieck konsistent (gemessen 2026-12-05: "Duration and EndDateTime
        // must match" / "Event duration cannot be negative"): ActivityDateTime =
        // Start = EndDateTime - DurationInMinutes. All-Day (endDt = null) hat
        // keine Dreieck-Pruefung (gemessen: akzeptiert). ActivityDateTime wird
        // von dieser Org verlangt, obwohl describe nillable=true zeigt.
        Integer duration = 60;
        DateTime start = (endDt == null)
            ? DateTime.newInstance(activityDate, Time.newInstance(0, 0, 0, 0))
            : endDt.addMinutes(-duration);
        Event e = new Event(WhatId = accountId, ActivityDate = activityDate,
                            ActivityDateTime = start,
                            EndDateTime = endDt, OwnerId = closer.Id,
                            DurationInMinutes = duration);
        System.runAs(closer) { insert e; }
        return e.Id;
    }

    private static Account readAccount(Id id) {
        Account a;
        System.runAs(closer) {
            a = [SELECT Id, Last_Contact_Date__c, Last_Contact_Channel__c, Last_Contact_By__c
                 FROM Account WHERE Id = :id LIMIT 1];
        }
        return a;
    }

    private static String closerName() {
        User cu = [SELECT Name FROM User WHERE Id = :closer.Id LIMIT 1];
        return cu.Name;
    }

    /** Date.today() unter derselben Perspektive wie der Controller unter Test
     *  (runAs closer). Gemessen 2026-12-05: Test-Rumpf (Europe/Berlin) und
     *  runAs-Controller (America/Los_Angeles) koennen einen Tag auseinander-
     *  liegen — Grenz-Tests duerfen das nicht ausschlachten. */
    private static Date closerToday() {
        Date d;
        System.runAs(closer) { d = Date.today(); }
        return d;
    }

    // ---------------------------------------------------------------- AC1

    @isTest
    static void ac1_completedCall_setsAllThreeFields() {
        initCloser('ac1c');
        Account a = newAccountUnderCloser('TEST-504-AC1C');
        Date d = Date.today().addDays(-3);
        insertCall(a.Id, d, 'Completed');
        Account after = readAccount(a.Id);
        System.assertEquals(d, after.Last_Contact_Date__c, 'AC1: Datum = ActivityDate des Calls');
        System.assertEquals('Call', after.Last_Contact_Channel__c, 'AC1: Kanal = Call');
        System.assertEquals(closerName(), after.Last_Contact_By__c, 'AC1: von = Owner-Name-Snapshot');
    }

    @isTest
    static void ac1_completedEmail_setsChannelEmail() {
        initCloser('ac1e');
        Account a = newAccountUnderCloser('TEST-504-AC1E');
        insertEmail(a.Id, Date.today().addDays(-1));
        Account after = readAccount(a.Id);
        System.assertEquals('Email', after.Last_Contact_Channel__c, 'AC1: Kanal = Email');
        System.assertEquals(Date.today().addDays(-1), after.Last_Contact_Date__c, 'AC1: Datum');
    }

    @isTest
    static void ac1_completedMeeting_setsChannelMeeting() {
        initCloser('ac1m');
        Account a = newAccountUnderCloser('TEST-504-AC1M');
        Date d = Date.today().addDays(-2);
        // Ende MUSS auf dem ActivityDate-Tag liegen, sonst widerspricht das
        // dem Zeit-Dreieck (gemessen 2026-12-05).
        insertMeeting(a.Id, d, DateTime.newInstance(d, Time.newInstance(17, 0, 0, 0)));
        Account after = readAccount(a.Id);
        System.assertEquals(d, after.Last_Contact_Date__c, 'AC1: Datum = ActivityDate des Termins');
        System.assertEquals('Meeting', after.Last_Contact_Channel__c, 'AC1: Kanal = Meeting');
        System.assertEquals(closerName(), after.Last_Contact_By__c, 'AC1: von = Owner-Name-Snapshot');
    }

    // ---------------------------------------------------------------- AC3

    @isTest
    static void ac3_noCountedActivity_allThreeNull() {
        initCloser('ac3');
        Account a = newAccountUnderCloser('TEST-504-AC3');
        insertCall(a.Id, Date.today(), 'Not Started'); // existiert, zaehlt aber nicht
        Account after = readAccount(a.Id);
        System.assertEquals(null, after.Last_Contact_Date__c, 'AC3: kein zaehlender Kontakt → Datum null');
        System.assertEquals(null, after.Last_Contact_Channel__c, 'AC3: Kanal null');
        System.assertEquals(null, after.Last_Contact_By__c, 'AC3: von null');
    }

    // ---------------------------------------------------------------- AC4

    @isTest
    static void ac4_openTaskAndFutureEvent_notCounted() {
        initCloser('ac4');
        Account a = newAccountUnderCloser('TEST-504-AC4');
        insertCall(a.Id, Date.today(), 'Not Started');
        Date tomorrow = Date.today().addDays(1);
        insertMeeting(a.Id, tomorrow, DateTime.newInstance(tomorrow, Time.newInstance(10, 0, 0, 0)));
        Account after = readAccount(a.Id);
        System.assertEquals(null, after.Last_Contact_Date__c, 'AC4: offener Task + zukünftiger Termin zählen nicht');
    }

    @isTest
    static void ac4_allDayEvent_countsFromActivityDate() {
        initCloser('ad');
        Account aToday = newAccountUnderCloser('TEST-504-ADAY');
        Account aFuture = newAccountUnderCloser('TEST-504-AFUT');
        // SCRUM-517 ADR-4 (511-Flake): der Zaehler vergleicht ActivityDate gegen
        // Date.today() im Handler-Kontext; Test-Thread (Europe/Berlin) und
        // runAs-Controller (America/Los_Angeles) koennen um Mitternacht einen Tag
        // auseinanderliegen. "Gestern in closerToday()" ist in JEDEr Zeitzone
        // <= heute in JEDEr Zeitzone -> Zaehlfall deterministisch (bewiesenes
        // Muster wie ac6). Der Zukunftsfall (+2) zaehlt in keiner Konstellation.
        insertMeeting(aToday.Id, closerToday().addDays(-1), null); // All-Day, gestern → zählt
        insertMeeting(aFuture.Id, closerToday().addDays(2), null); // All-Day, Zukunft → zählt nicht
        System.assertEquals('Meeting', readAccount(aToday.Id).Last_Contact_Channel__c,
            'AC4: All-Day zaehlt ab ActivityDate');
        System.assertEquals(null, readAccount(aFuture.Id).Last_Contact_Date__c,
            'AC4: zukuenftiger All-Day zaehlt nicht');
    }

    // ------------------------------------- SCRUM-517 ADR-4: countsAllDay boundary matrix

    /**
     * Reine Grenz-Unit-Tests — keine Org-Uhr, keine Zeitzone: der Helper nimmt
     * beide Daten selbst. activityDate ∈ {T-1, T, T+1} × evalToday ∈ {T-1, T,
     * T+1} plus null. Damit ist "zu jeder Uhrzeit und an jedem Tag dasselbe
     * korrekte Ergebnis" deterministisch bewiesen (ADR-4 Schritt 2).
     */
    @isTest
    static void scrum517_countsAllDay_boundaryMatrix() {
        Date t = Date.valueOf('2026-12-09');
        System.assertEquals(true,  AccountLastContactHandler.countsAllDay(t.addDays(-1), t.addDays(-1)), 'A=T-1 E=T-1');
        System.assertEquals(true,  AccountLastContactHandler.countsAllDay(t.addDays(-1), t),            'A=T-1 E=T');
        System.assertEquals(true,  AccountLastContactHandler.countsAllDay(t.addDays(-1), t.addDays(1)), 'A=T-1 E=T+1');
        System.assertEquals(false, AccountLastContactHandler.countsAllDay(t,          t.addDays(-1)),   'A=T   E=T-1');
        System.assertEquals(true,  AccountLastContactHandler.countsAllDay(t,          t),                'A=T   E=T');
        System.assertEquals(true,  AccountLastContactHandler.countsAllDay(t,          t.addDays(1)),     'A=T   E=T+1');
        System.assertEquals(false, AccountLastContactHandler.countsAllDay(t.addDays(1), t.addDays(-1)),  'A=T+1 E=T-1');
        System.assertEquals(false, AccountLastContactHandler.countsAllDay(t.addDays(1), t),              'A=T+1 E=T');
        System.assertEquals(true,  AccountLastContactHandler.countsAllDay(t.addDays(1), t.addDays(1)),   'A=T+1 E=T+1');
        System.assertEquals(false, AccountLastContactHandler.countsAllDay(null, t),                      'A=null E=T');
    }

    // ---------------------------------------------------------------- AC6 / ADR-5

    @isTest
    static void ac6_sameDay_eventWinsTieBreak() {
        initCloser('tie');
        Account a = newAccountUnderCloser('TEST-504-TIE');
        //estern statt heute: Ein "bereits beendetes" Event ist in der ersten
        // Stunde des Tages nur auf VORGestern platzierbar — gestern 23:00 ist
        // immer beendet und deterministisch (kein Mitternachts-Flaking).
        Date d = closerToday().addDays(-1);
        insertCall(a.Id, d, 'Completed');
        insertMeeting(a.Id, d, DateTime.newInstance(d, Time.newInstance(23, 0, 0, 0)));
        Account after = readAccount(a.Id);
        System.assertEquals(d, after.Last_Contact_Date__c, 'AC6: Gleichstand beim Datum');
        System.assertEquals('Meeting', after.Last_Contact_Channel__c,
            'AC6/ADR-5: Event gewinnt Tie-Break (Id-Praefix 00U > 00T)');
    }

    // ---------------------------------------------------------------- AC9 Governor

    @isTest
    static void ac9_recompute600Activities_withinBounds() {
        initCloser('ac9');
        Account a = newAccountUnderCloser('TEST-504-AC9');
        Date today = Date.today();
        List<Task> tasks = new List<Task>();
        for (Integer i = 0; i < 600; i++) {
            tasks.add(new Task(WhatId = a.Id, ActivityDate = today.addDays(-Math.mod(i, 30)),
                               Subject = 'Call', Status = 'Completed'));
        }
        System.runAs(closer) { insert tasks; } // Trigger-Durchlauf ausserhalb des Messfensters
        Integer queries = 0;
        Integer dmls = 0;
        Test.startTest();
        System.runAs(closer) {
            AccountLastContactHandler.recompute(new Set<Id>{ a.Id });
            queries = Limits.getQueries();
            dmls = Limits.getDmlStatements();
        }
        Test.stopTest();
        System.assert(queries <= 6, 'AC9: SOQL-Bound eingehalten, aber: ' + queries);
        System.assert(dmls <= 1, 'AC9: DML-Bound eingehalten, aber: ' + dmls);
    }

    @isTest
    static void ac9_controller_oneQueryPerMethod() {
        initCloser('ctl');
        Account a = newAccountUnderCloser('TEST-504-CTL');
        Integer q1 = 0;
        Integer q2 = 0;
        Test.startTest();
        System.runAs(closer) {
            SCRUM504LastContactController.getLastContact(String.valueOf(a.Id));
            q1 = Limits.getQueries();
            SCRUM504LastContactController.getAttentionList();
            q2 = Limits.getQueries();
        }
        Test.stopTest();
        System.assertEquals(1, q1, 'AC9: getLastContact = genau 1 SOQL');
        System.assertEquals(1, q2 - q1, 'AC9: getAttentionList = genau 1 SOQL');
    }

    // ---------------------------------------------------------------- Rebuilder / Nachtlauf

    @isTest
    static void rebuilder_healsStale_secondRunZeroWrites() {
        initCloser('reb');
        Account a = newAccountUnderCloser('TEST-504-REB');
        Date today = Date.today();
        insertCall(a.Id, today, 'Completed'); // Trigger setzt die korrekten Werte
        System.runAs(closer) {
            update new Account(Id = a.Id, Last_Contact_Date__c = today.addDays(-200),
                               Last_Contact_Channel__c = 'Email', Last_Contact_By__c = 'Alt');
        }
        Account stale = readAccount(a.Id);
        System.assertEquals(today.addDays(-200), stale.Last_Contact_Date__c, 'Fixture: Werte sind stale');
        Test.startTest();
        AccountLastContactRebuilder.runOnce();
        Test.stopTest();
        Account healed = readAccount(a.Id);
        System.assertEquals(today, healed.Last_Contact_Date__c, 'Rebuilder heilt auf das Aktivitaets-Datum');
        System.assertEquals('Call', healed.Last_Contact_Channel__c, 'Rebuilder heilt den Kanal');
        System.assertEquals(closerName(), healed.Last_Contact_By__c, 'Rebuilder heilt den Owner');
        Integer changed;
        System.runAs(closer) {
            changed = AccountLastContactHandler.recompute(new Set<Id>{ a.Id });
        }
        System.assertEquals(0, changed, 'mustWrite: 2. Lauf = 0 Writes (Nachtlauf idempotent)');
    }

    @isTest
    static void scheduler_execute_startsRebuilder() {
        initCloser('sch');
        Account a = newAccountUnderCloser('TEST-504-SCH');
        Date today = Date.today();
        insertCall(a.Id, today, 'Completed');
        System.runAs(closer) {
            update new Account(Id = a.Id, Last_Contact_Date__c = today.addDays(-200));
        }
        Test.startTest();
        new AccountLastContactScheduler().execute(null);
        Test.stopTest();
        Account healed = readAccount(a.Id);
        System.assertEquals(today, healed.Last_Contact_Date__c,
            'Scheduler hat den Batch gestartet, der die Werte heilt');
    }

    // ---------------------------------------------------------------- Trigger-Pfade

    @isTest
    static void trigger_reopenTask_fallsBackToNull() {
        initCloser('reopen');
        Account a = newAccountUnderCloser('TEST-504-REOP');
        Id tid = insertCall(a.Id, Date.today(), 'Completed');
        System.assertEquals(Date.today(), readAccount(a.Id).Last_Contact_Date__c, 'Nach Completion gesetzt');
        System.runAs(closer) {
            Task t = [SELECT Id, Status FROM Task WHERE Id = :tid LIMIT 1];
            t.Status = 'Not Started';
            update t;
        }
        Account after = readAccount(a.Id);
        System.assertEquals(null, after.Last_Contact_Date__c, 'Reopen faellt auf null zurueck');
        System.assertEquals(null, after.Last_Contact_Channel__c, 'Kanal zurueckgesetzt');
        System.assertEquals(null, after.Last_Contact_By__c, 'Von zurueckgesetzt');
    }

    @isTest
    static void trigger_deleteEvent_rebuildsToNull() {
        initCloser('edel');
        Account a = newAccountUnderCloser('TEST-504-EDEL');
        Date d = closerToday().addDays(-1);
        Id eid = insertMeeting(a.Id, d, DateTime.newInstance(d, Time.newInstance(23, 0, 0, 0)));
        System.assertEquals('Meeting', readAccount(a.Id).Last_Contact_Channel__c, 'Termin gesetzt');
        System.runAs(closer) {
            Event e = [SELECT Id FROM Event WHERE Id = :eid LIMIT 1];
            delete e;
        }
        Account after = readAccount(a.Id);
        System.assertEquals(null, after.Last_Contact_Date__c, 'Event-Löschung recomputed auf null');
        System.assertEquals(null, after.Last_Contact_Channel__c, 'Kanal zurueckgesetzt');
    }

    @isTest
    static void trigger_whatIdChange_rebuildsBothSides() {
        initCloser('mov');
        Account a1 = newAccountUnderCloser('TEST-504-MOV1');
        Account a2 = newAccountUnderCloser('TEST-504-MOV2');
        Task t = new Task(WhatId = a1.Id, ActivityDate = Date.today(), Subject = 'Call', Status = 'Completed');
        System.runAs(closer) { insert t; }
        System.assertEquals(Date.today(), readAccount(a1.Id).Last_Contact_Date__c, 'a1 nach Insert gesetzt');
        System.runAs(closer) {
            Task tt = [SELECT Id, WhatId FROM Task WHERE Id = :t.Id LIMIT 1];
            tt.WhatId = a2.Id;
            update tt;
        }
        System.assertEquals(null, readAccount(a1.Id).Last_Contact_Date__c, 'a1 faellt zurueck (Quelle weg)');
        System.assertEquals(Date.today(), readAccount(a2.Id).Last_Contact_Date__c, 'a2 wurde gesetzt (Ziel)');
    }

    @isTest
    static void trigger_updateEvent_endedCounts() {
        initCloser('eupd');
        Account a = newAccountUnderCloser('TEST-504-EUPD');
        // Termin endet morgen → zaehlt noch nicht.
        Date tm = closerToday().addDays(1);
        Id eid = insertMeeting(a.Id, tm, DateTime.newInstance(tm, Time.newInstance(10, 0, 0, 0)));
        System.assertEquals(null, readAccount(a.Id).Last_Contact_Date__c,
            'Zuenftiger Termin zaehlt nicht');
        // EndDateTime in der Vergangenheit (absoluter Instant — DateTime-
        // Vergleiche sind TZ-unabhaengig) → Trigger-UPDATE-Pfad rechnet neu.
        DateTime ended = DateTime.now().addMinutes(-30);
        System.runAs(closer) {
            Event e = [SELECT Id FROM Event WHERE Id = :eid LIMIT 1];
            e.ActivityDate = Date.newInstance(ended.year(), ended.month(), ended.day());
            e.ActivityDateTime = ended.addMinutes(-60);
            e.EndDateTime = ended;
            update e;
        }
        Account after = readAccount(a.Id);
        System.assertEquals('Meeting', after.Last_Contact_Channel__c,
            'Update: beendeter Termin zaehlt');
        System.assert(after.Last_Contact_Date__c != null, 'Update: Datum gesetzt');
    }

    @isTest
    static void trigger_deleteTask_rebuildsToNull() {
        initCloser('tdel');
        Account a = newAccountUnderCloser('TEST-504-TDEL');
        Id tid = insertCall(a.Id, closerToday(), 'Completed');
        System.assertEquals('Call', readAccount(a.Id).Last_Contact_Channel__c,
            'Nach Completion gesetzt');
        System.runAs(closer) {
            Task t = [SELECT Id FROM Task WHERE Id = :tid LIMIT 1];
            delete t;
        }
        System.assertEquals(null, readAccount(a.Id).Last_Contact_Date__c,
            'Task-Löschung recomputed auf null');
    }

    // ---------------------------------------------------------------- Guards

    @isTest
    static void recompute_guards() {
        System.assertEquals(0, AccountLastContactHandler.recompute(null), 'null → 0');
        System.assertEquals(0, AccountLastContactHandler.recompute(new Set<Id>()), 'leer → 0');
        // Nicht-Account-WhatId (Konto-Praefix 003) wird gefiltert → kein Query, 0 Writes.
        System.assertEquals(0, AccountLastContactHandler.recompute(new Set<Id>{ '003500000000001' }),
            'Fremd-Praefix → 0');
    }
}
