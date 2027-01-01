/**
 * SCRUM-587 AC7: 5 working days after arrival, holidays excluded, exactly
 * one reminder task, never a second.
 *
 * The weekday/holiday math is RecallDeadlineService (SCRUM-564, in Prod) —
 * this test verifies the delegation with FIXED dates (2027-01-04 is a
 * Monday) and a holiday fixture (O-1: Feiertag__c has 0 records in
 * Test-Org, measured 2027-01-01 — the holiday half is only observable
 * with a fixture).
 *
 * Batch run: injected asOf (house CaseReminderBatch/RecallDeadlineBatch
 * shape) so the candidate query sees the deadline as passed without
 * waiting. "Never twice" = Reminder_Sent_At__c flag + second run.
 *
 * @author developer-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM587DeviceReturnDeadlineTest {

    private static Profile stdProfile;
    private static Id accountId;
    private static Id deviceId;

    private static void baseSetup() {
        stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    }

    /** Fixture user by tag — @TestSetup statics do NOT survive into the
     *  test method (measured 2027-01-01), so re-query by LastName. */
    private static User userByTag(String tag) {
        String ln = 'SCRUM-587 ' + tag;
        List<User> found = [SELECT Id FROM User WHERE LastName = :ln LIMIT 1];
        System.assert(!found.isEmpty(), 'fixture user missing: ' + ln);
        return found[0];
    }

    private static User mkUser(String n) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-587 ' + n,
            Alias = ('s587d' + n).left(8),
            Email = 'scr587d_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr587d_' + n + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML
        return u;
    }

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(!found.isEmpty(),
            'precondition: Permission Set ' + psName + ' is deployed in Test-Org');
        return found[0].Id;
    }

    @TestSetup
    static void makeData() {
        baseSetup();
        User svc = mkUser('svc');
        insert new PermissionSetAssignment(
            AssigneeId = svc.Id, PermissionSetId = lookupPs('SCRUM587_Service_Entry'));
        insert new PermissionSetAssignment(
            AssigneeId = svc.Id, PermissionSetId = lookupPs('SCRUM587_Return_Read'));
        // SETUP DML ONLY — business seeds live in the test methods
        // (seedFixtures), house MIXED_DML rule 438/442/483.
    }

    private static void seedFixtures() {
        Account a = new Account(Name = 'SCRUM-587 Fristkunde');
        insert a;
        accountId = a.Id;
        Product2 prod = new Product2(Name = 'SCRUM-587 Testprodukt Frist');
        insert prod;
        Delivered_Device__c d = new Delivered_Device__c(
            Customer__c = accountId,
            Delivery_Date__c = Date.today().addDays(-5),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-FRIST'
        );
        insert d;
        deviceId = d.Id;
    }

    // ---- Fixed-date unit: Monday + 5 working days, no holiday -------------
    @isTest
    static void deadlineFiveWorkingDaysNoHoliday() {
        seedFixtures(); // business seeds — see makeData comment
        // Precondition: no holiday inside the window — otherwise the org
        // data, not the code, moves the deadline. Feiertag__c measured 0
        // records (2027-01-01, Architect); fail loudly if that changed.
        Integer holidaysInWindow = [
            SELECT COUNT() FROM Feiertag__c
            WHERE Datum__c >= :Date.newInstance(2027, 1, 4)
              AND Datum__c <= :Date.newInstance(2027, 1, 12)
        ];
        System.assertEquals(0, holidaysInWindow,
            'Precondition: no Feiertag__c in 2027-01-04..12 — the fixture-free '
                + 'expectation only holds while the holiday table is empty there.');

        // 2027-01-04 is a Monday. Tue 5, Wed 6, Thu 7, Fri 8, Mon 11.
        DateTime deadline = DeviceReturnDeadlineService.deadlineFromArrival(
            Date.newInstance(2027, 1, 4));
        System.assertEquals(Date.newInstance(2027, 1, 11), deadline.date(),
            '5 working days after Mon 2027-01-04 = Mon 2027-01-11.');
        System.assertEquals(23, deadline.hour());
        System.assertEquals(59, deadline.minute());
        // Null anchor: no deadline (coverage of the null branch).
        System.assertEquals(null, DeviceReturnDeadlineService.deadlineFromArrival(null),
            'No arrival date -> no deadline.');
    }

    // ---- Scheduler class: starts the batch (covers the Schedulable) --------
    @isTest
    static void schedulerStartsBatch() {
        Test.startTest();
        new DeviceReturnDeadlineScheduler().execute(null);
        Test.stopTest();
        // Fixture state: no overdue candidate -> no task; the class ran.
        System.assertEquals(0, [SELECT COUNT() FROM Task],
            'The scheduler ran; with no candidates it created nothing.');
    }

    // ---- O-1 fixture: a holiday shifts the deadline -----------------------
    @isTest
    static void deadlineHolidayShiftsDeadline() {
        seedFixtures(); // business seeds — see makeData comment
        insert new Feiertag__c(
            Datum__c = Date.newInstance(2027, 1, 5),
            Bezeichnung__c = 'Test-Feiertag SCRUM-587'
        );
        // Tue 5 is a holiday: Wed 6, Thu 7, Fri 8, Mon 11, Tue 12.
        DateTime deadline = DeviceReturnDeadlineService.deadlineFromArrival(
            Date.newInstance(2027, 1, 4));
        System.assertEquals(Date.newInstance(2027, 1, 12), deadline.date(),
            'Holiday 2027-01-05 pushes the 5th working day to 2027-01-12.');
    }

    // ---- AC7: exactly one task, owner = record owner, never twice ---------
    @isTest
    static void ac7_oneReminderTaskNeverTwice() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        Id returnId;
        System.runAs(svc) {
            Device_Return__c r = new Device_Return__c(
                Device__c = deviceId,
                Account__c = accountId,
                Reason__c = 'Falsches_Modell',
                Notification_Date__c = Date.today()
            );
            insert r;
            r.Status__c = 'Eingetroffen'; // arrival = today, deadline = +5 wd
            update r;
            returnId = r.Id;
        }

        // asOf 10 days ahead: the deadline has passed, the row is a candidate.
        // ONE startTest/stopTest pair for both runs (house rule: a second
        // pair in the same method throws FinalException "Testing already
        // started" — gemessen 2027-01-01).
        DateTime asOf = DateTime.now().addDays(10);
        Test.startTest();
        Database.executeBatch(new DeviceReturnDeadlineBatch(asOf, 200), 200);
        // Second run inside the SAME limits window: must not create a
        // second task ("never twice").
        Database.executeBatch(new DeviceReturnDeadlineBatch(asOf, 200), 200);
        Test.stopTest();

        List<Task> tasks = [SELECT OwnerId, WhatId, Subject, ActivityDate
                            FROM Task WHERE WhatId = :returnId];
        System.assertEquals(1, tasks.size(),
            'AC7: exactly one reminder task per overdue return — and none on '
                + 'the second run.');
        Device_Return__c flagged = [SELECT OwnerId, Reminder_Sent_At__c
                                    FROM Device_Return__c WHERE Id = :returnId];
        System.assertEquals(svc.Id, tasks[0].OwnerId,
            'AC7/PO-assumption 1: the task goes to the record owner.');
        System.assertEquals(returnId, tasks[0].WhatId);
        System.assertNotEquals(null, flagged.Reminder_Sent_At__c,
            'AC7: the flag is set — the "never twice" gate.');
    }

    // ---- Not overdue: no task ---------------------------------------------
    @isTest
    static void ac7_notOverdueNoTask() {
        seedFixtures(); // business seeds — see makeData comment
        User svc = userByTag('svc');
        Id returnId;
        System.runAs(svc) {
            Device_Return__c r = new Device_Return__c(
                Device__c = deviceId,
                Account__c = accountId,
                Reason__c = 'Passt_Nicht',
                Notification_Date__c = Date.today()
            );
            insert r;
            r.Status__c = 'Eingetroffen';
            update r;
            returnId = r.Id;
        }
        // asOf = today: deadline (>= 5 working days out) has NOT passed.
        Test.startTest();
        Database.executeBatch(new DeviceReturnDeadlineBatch(System.now(), 200), 200);
        Test.stopTest();
        System.assertEquals(0, [SELECT COUNT() FROM Task WHERE WhatId = :returnId],
            'A fresh return is not overdue — no task.');
    }

    // ---- Review-Befund PR #327: Late__c / Overdue__c POSITIVE --------------
    // The rules existed twice (formula + Apex copy in the handler) and only
    // the Apex copy was covered — a broken formula would have left the
    // suite green. These tests assert the formula values themselves.
    @isTest
    static void lateAndOverdueFlagsArePositive() {
        seedFixtures(); // Fristkunde account + device delivered 5 days ago
        User svc = userByTag('svc');
        // Second device of the SAME customer, delivered 60 days ago.
        Product2 prod = [SELECT Id FROM Product2
                         WHERE Name = 'SCRUM-587 Testprodukt Frist' LIMIT 1];
        Delivered_Device__c lateDev = new Delivered_Device__c(
            Customer__c = accountId,
            Delivery_Date__c = Date.today().addDays(-60),
            Product__c = prod.Id,
            Serial_Number__c = 'S587-LATE-FLAG'
        );
        insert lateDev;

        Id normalReturnId;
        Id lateReturnId;
        System.runAs(svc) {
            Device_Return__c normal = new Device_Return__c(
                Device__c = deviceId, Account__c = accountId,
                Reason__c = 'Falsches_Modell', Notification_Date__c = Date.today());
            insert normal;
            normalReturnId = normal.Id;
            Device_Return__c late = new Device_Return__c(
                Device__c = lateDev.Id, Account__c = accountId,
                Reason__c = 'Falsches_Modell', Notification_Date__c = Date.today());
            insert late;
            lateReturnId = late.Id;
            // Arrival -> deadline = today + 5 working days (future).
            normal.Status__c = 'Eingetroffen';
            update normal;
        }

        // Late flag: positive for the 60-day-old device, negative in window.
        List<Device_Return__c> flags = [SELECT Id, Late__c, Overdue__c
                                        FROM Device_Return__c
                                        WHERE Id IN :new List<Id>{ normalReturnId, lateReturnId }];
        Map<Id, Device_Return__c> byId = new Map<Id, Device_Return__c>(flags);
        System.assertEquals(true, byId.get(lateReturnId).Late__c,
            'Late__c POSITIVE: notification 60 days after delivery.');
        System.assertEquals(false, byId.get(normalReturnId).Late__c,
            'Late__c negative inside the 30-day window.');
        System.assertEquals(false, byId.get(normalReturnId).Overdue__c,
            'Overdue__c false while the deadline is in the future.');

        // Overdue flag: push the deadline into the past -> POSITIVE.
        System.runAs(svc) {
            Device_Return__c normal = [SELECT Status__c, Deadline_At__c
                                       FROM Device_Return__c WHERE Id = :normalReturnId];
            normal.Deadline_At__c = DateTime.now().addDays(-1);
            update normal; // Edit-FLS on Deadline_At__c (ADR-8, Entry PS)
        }
        System.assertEquals(true,
            [SELECT Overdue__c FROM Device_Return__c WHERE Id = :normalReturnId].Overdue__c,
            'Overdue__c POSITIVE: deadline passed, status not terminal.');

        // Terminal state switches Overdue off (formula clause).
        System.runAs(svc) {
            Device_Return__c decided = [SELECT Status__c, Deadline_At__c
                                        FROM Device_Return__c WHERE Id = :normalReturnId];
            decided.Status__c = 'Pruefung';
            update decided;
            decided.Status__c = 'Entschieden';
            decided.Decision__c = 'Ablehnung';
            decided.Decision_Reason__c = 'Nicht erstattet nach Pruefung.';
            update decided;
        }
        System.assertEquals(false,
            [SELECT Overdue__c FROM Device_Return__c WHERE Id = :normalReturnId].Overdue__c,
            'Overdue__c false once decided (terminal).');
    }
}