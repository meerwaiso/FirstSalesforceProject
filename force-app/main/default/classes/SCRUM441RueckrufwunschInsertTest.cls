/**
 * [SCRUM-441] Rueckrufwish at INSERT — K1/K2/K5 (docs/SCRUM-441-design.md).
 *
 * K1  bulk insert of 25 Opportunities with Rueckruf_desired__c = true AND a future
 *     Rueckruf_am__c at insert time (the ValRule pair needs both) -> exactly 25 open
 *     callback Tasks, Task shape byte-identical to the SCRUM-440 update path:
 *     Subject 'Rückruf: '+Name, Priority High, Status Not Started,
 *     ActivityDate = date(Rueckruf_am), OwnerId = Opportunity.CreatedById.
 * K2  dedup on insert: one Task per record; when one save creates the record AND
 *     amends it later, the SOQL dedup (not the per-invocation flag) keeps it at one
 *     Task — the update half still runs (measured via the moved ActivityDate).
 * K5  governor: 200-record import -> measured Limits.getQueries() delta == 1 for
 *     the handler (one bulkified query per invocation, no per-record queries).
 *
 * K3 (AC3-AC5 no regression) is NOT restated here: SCRUM440RueckrufwunschTest and
 *     SCRUM440RueckrufwunschFlsTest stay untouched and run in the same batch.
 * K4 (negative access) lives in SCRUM441RueckrufwunschInsertFlsTest.
 *
 * Execution context (house SCRUM-432 / SCRUM-440 Vorbild): the two Opportunity
 * fields are FLS-gated, so the Opportunity DML runs under System.runAs(<Standard
 * User> + SCRUM440_Rueckrufwunsch). The User/PSA setup inserts run BEFORE runAs
 * (CI enforces MIXED_DML: setup DML strictly first, all later DML under the SAME
 * user). Event-handler Apex runs in the runAs user's mode, so that user also needs
 * the Task grants — the Standard User profile carries them (proven by the
 * SCRUM-440 update path creating Tasks the same way).
 *
 * EIN bulk insert per batch (house SCRUM-437): separate insert statements would
 * fire the pre-existing SCRUM-416 rollup handler per record and blow the 100-query
 * limit in the SETUP, not in this handler.
 */
@isTest
private class SCRUM441RueckrufwunschInsertTest {

    private static Datetime futureDate() {
        return Datetime.now().addDays(2);
    }

    /** Standard User + SCRUM440_Rueckrufwunsch (the existing PS — no new grants). */
    private static User prepareUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM441 ' + tag,
            Alias             = tag,
            Email             = tag + '@example.invalid',
            Username          = tag + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'America/Los_Angeles'
        );
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM440_Rueckrufwunsch' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        return u;
    }

    /** K1: 25 inserted, checked records -> 25 Tasks with the SCRUM-440 Task shape. */
    @isTest
    static void k1_bulkInsert25_createsOneTaskEach() {
        User u = prepareUser('k1');   // setup DML (User + PSA) FIRST
        System.runAs(u) {
            Account a = new Account(Name = 'V441 K1');
            insert a;
            Datetime due = futureDate();
            List<Opportunity> seeds = new List<Opportunity>();
            for (Integer i = 0; i < 25; i++) {
                seeds.add(new Opportunity(
                    Name                = 'V441 k1-' + i,
                    AccountId           = a.Id,
                    StageName           = 'Prospecting',
                    CloseDate           = Date.today().addMonths(3),
                    Rueckruf_desired__c = true,
                    Rueckruf_am__c      = due
                ));
            }
            insert seeds;   // EIN bulk insert -> ONE after-insert event

            Set<Id> oppIds = new Set<Id>();
            for (Opportunity o : seeds) {
                oppIds.add(o.Id);
            }
            System.assertEquals(25, oppIds.size(), 'K1 setup: 25 distinct Opportunities');

            Map<Id, Opportunity> live = new Map<Id, Opportunity>();
            for (Opportunity o : [SELECT Id, Name, CreatedById FROM Opportunity WHERE Id IN :oppIds]) {
                live.put(o.Id, o);
            }
            System.assertEquals(25, live.size(), 'K1: all 25 records exist');

            List<Task> tasks = [SELECT Id, Subject, Status, Priority, ActivityDate, WhatId, OwnerId
                                FROM Task WHERE WhatId IN :oppIds AND Subject LIKE 'Rückruf:%'];
            System.assertEquals(25, tasks.size(), 'K1: 25 checked inserts -> 25 Tasks (measured count)');

            Map<Id, Integer> perOpp = new Map<Id, Integer>();
            for (Task t : tasks) {
                perOpp.put(t.WhatId, (perOpp.containsKey(t.WhatId) ? perOpp.get(t.WhatId) : 0) + 1);
                Opportunity o = live.get(t.WhatId);
                System.assertNotEquals(null, t.WhatId, 'K1: Task linked via WhatId');
                System.assertEquals('Rückruf: ' + o.Name, t.Subject, 'K1: Subject byte-identical to SCRUM-440');
                System.assertEquals('High', t.Priority, 'K1: Priority High');
                System.assertEquals('Not Started', t.Status, 'K1: Status Not Started');
                System.assertEquals(due.date(), t.ActivityDate, 'K1: ActivityDate = date(Rueckruf_am)');
                System.assertEquals(o.CreatedById, t.OwnerId, 'K1: OwnerId = Opportunity.CreatedById');
            }
            for (Id k : perOpp.keySet()) {
                System.assertEquals(1, perOpp.get(k), 'K1: exactly ONE Task per inserted record (no duplicate)');
            }
            System.assertEquals(25, perOpp.size(), 'K1: EVERY one of the 25 records got a Task');
        }
    }

    /** K2: one save creates the record AND amends it -> still ONE open Task. */
    @isTest
    static void k2_createThenAmend_dedupNotFlag() {
        User u = prepareUser('k2');   // setup DML FIRST
        System.runAs(u) {
            Account a = new Account(Name = 'V441 K2');
            insert a;
            Opportunity o = new Opportunity(
                Name                = 'V441 k2 dedup',
                AccountId           = a.Id,
                StageName           = 'Prospecting',
                CloseDate           = Date.today().addMonths(3),
                Rueckruf_desired__c = true,
                Rueckruf_am__c      = futureDate()
            );
            insert o;   // after-insert: Task created

            List<Task> afterInsert = [SELECT Id, Status, ActivityDate
                                      FROM Task WHERE WhatId = :o.Id AND Subject LIKE 'Rückruf:%' AND IsClosed = false];
            System.assertEquals(1, afterInsert.size(), 'K2: the insert half created exactly one open Task');

            Datetime later = futureDate().addHours(6);
            o.Rueckruf_am__c = later;
            update o;   // after-update in the SAME transaction

            List<Task> afterAmend = [SELECT Id, Status, ActivityDate
                                     FROM Task WHERE WhatId = :o.Id AND Subject LIKE 'Rückruf:%' AND IsClosed = false];
            System.assertEquals(1, afterAmend.size(),
                'K2: still ONE Task — the bulkified SOQL dedup guarded it, not the per-invocation flag');
            System.assertEquals(later.date(), afterAmend[0].ActivityDate,
                'K2: the update half DID run (ActivityDate moved to the amended date)');
        }
    }

    /** K2b: inserted record unchecked later -> the Task goes to Deferred, like the
     * existing path (SCRUM-440 AC5). */
    @isTest
    static void k2b_insertThenUncheck_defersTask() {
        User u = prepareUser('k2b');  // setup DML FIRST
        System.runAs(u) {
            Account a = new Account(Name = 'V441 K2b');
            insert a;
            Opportunity o = new Opportunity(
                Name                = 'V441 k2b defer',
                AccountId           = a.Id,
                StageName           = 'Prospecting',
                CloseDate           = Date.today().addMonths(3),
                Rueckruf_desired__c = true,
                Rueckruf_am__c      = futureDate()
            );
            insert o;
            System.assertEquals(1,
                [SELECT Id FROM Task WHERE WhatId = :o.Id AND Subject LIKE 'Rückruf:%' AND IsClosed = false].size(),
                'K2b setup: insert created the open Task');

            o.Rueckruf_desired__c = false;
            update o;

            List<Task> tasks = [SELECT Id, Status, IsClosed FROM Task
                                WHERE WhatId = :o.Id AND Subject LIKE 'Rückruf:%'];
            System.assertEquals(1, tasks.size(), 'K2b: Task NOT deleted');
            System.assertEquals('Deferred', tasks[0].Status, 'K2b: open Task set to Deferred (AC5 behaviour)');
            System.assertEquals(false, tasks[0].IsClosed, 'K2b: still open');
        }
    }

    /** K7 (Architect comment 23990): ONE save that CREATES 25 records and AMENDS one
     * pre-existing record -> 26 Tasks (25 + 1). Measured with two DML statements in one
     * transaction, which is the Apex equivalent of a mixed Data-Loader save; a literal
     * Database/dataLoader call is exercised by the Tester. */
    @isTest
    static void k7_oneSaveCreates25AndAmendsOne_26Tasks() {
        User u = prepareUser('k7');   // setup DML FIRST
        System.runAs(u) {
            Account a = new Account(Name = 'V441 K7');
            insert a;
            Opportunity existing = new Opportunity(
                Name      = 'V441 k7 existing',
                AccountId = a.Id,
                StageName = 'Prospecting',
                CloseDate = Date.today().addMonths(3)
            );
            insert existing;   // unchecked, i.e. already in the org before the save

            List<Opportunity> fresh = new List<Opportunity>();
            for (Integer i = 0; i < 25; i++) {
                fresh.add(new Opportunity(
                    Name                = 'V441 k7-new-' + i,
                    AccountId           = a.Id,
                    StageName           = 'Prospecting',
                    CloseDate           = Date.today().addMonths(3),
                    Rueckruf_desired__c = true,
                    Rueckruf_am__c      = futureDate()
                ));
            }
            insert fresh;                    // 25 created, checked at insert
            existing.Rueckruf_desired__c = true;
            existing.Rueckruf_am__c = futureDate().addHours(3);
            update existing;                 // one pre-existing record amended, same save

            Set<Id> ids = new Set<Id>();
            for (Opportunity o : fresh) {
                ids.add(o.Id);
            }
            ids.add(existing.Id);
            List<Task> tasks = [SELECT Id, Subject FROM Task WHERE WhatId IN :ids AND Subject LIKE 'Rückruf:%'];
            System.assertEquals(26, tasks.size(),
                'K7 MEASURED: 25 created + 1 amended in one save -> 26 Tasks');
        }
    }

    /** K5: 200-record import -> measured ONE handler query per invocation. */
    @isTest
    static void k5_bulk200_oneQueryPerInvocation() {
        User u = prepareUser('k5');   // setup DML FIRST
        System.runAs(u) {
            Account a = new Account(Name = 'V441 K5');
            insert a;
            List<Opportunity> seeds = new List<Opportunity>();
            for (Integer i = 0; i < 200; i++) {
                seeds.add(new Opportunity(
                    Name      = 'V441 k5-' + i,
                    AccountId = a.Id,
                    StageName = 'Prospecting',
                    CloseDate = Date.today().addMonths(3)
                ));
            }
            insert seeds;   // unchecked at insert -> handler finds no candidate

            Set<Id> ids = new Set<Id>();
            for (Opportunity o : seeds) {
                ids.add(o.Id);
            }
            System.assertEquals(200, ids.size(), 'K5 setup: 200 records');

            // End state on SOQL-backed records (CreatedById needed for Task.OwnerId).
            List<Opportunity> after = new List<Opportunity>();
            for (Opportunity o : [SELECT Id, Name, CreatedById, Rueckruf_desired__c, Rueckruf_am__c
                                  FROM Opportunity WHERE Id IN :ids]) {
                o.Rueckruf_desired__c = true;
                o.Rueckruf_am__c = futureDate();
                after.add(o);
            }
            System.assertEquals(200, after.size(), 'K5: 200 end-state records');

            Integer queriesBefore = Limits.getQueries();
            RueckrufTaskHandler.handleAfterInsert(after);   // isolated call (house SCRUM-437)
            Integer handlerQueries = Limits.getQueries() - queriesBefore;
            System.assertEquals(1, handlerQueries,
                'K5 MEASURED: exactly ONE bulkified Task query per invocation, independent of record count');

            List<Task> tasks = [SELECT Id, Subject FROM Task WHERE WhatId IN :ids AND Subject LIKE 'Rückruf:%'];
            System.assertEquals(200, tasks.size(), 'K5: 200 Tasks from ONE insert batch (no per-record blowup)');
        }
    }
}
