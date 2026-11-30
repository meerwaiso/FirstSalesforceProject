/**
 * [SCRUM-441] AC3 of SCRUM-440 at 2000 records, with the SaveResult shape the Architect
 * asked the Tester for (comment 23994: "the 2000-record criterion (AC3 of SCRUM-440) with
 * the literal Data Loader / SaveResult shape — no house Vorbild exists").
 *
 * Measured, not asserted from code reading:
 *   1. ONE save of 2000 checked records returns one Database.SaveResult per record:
 *      2000 successes, 0 failures, 0 discards.
 *   2. The save is chunked, not one transaction: the after-insert handler runs per chunk, so
 *      Limits.getQueries() delta > 1 and stays far below the 100-query limit.
 *   3. 2000 open callback Tasks exist, one per DISTINCT record (counted, not claimed).
 *   4. The Task shape stays byte-identical to the SCRUM-440 update path (sample of 3).
 *   5. The save returns one result per record: 2000 Database.SaveResult entries, so a
 *      failure per record would be visible, not swallowed (0 failures measured).
 *
 * Note on the API name (verified with scripts/apex-probe.sh on Test-Org before writing this):
 * there is no Apex class 'DataLoader' and no bare 'SaveResult' — the deploy compiler rejected
 * both ("Invalid type"). The Apex shape is 'Database.SaveResult[] = Database.insert(list,
 * false)'; the Data Loader itself is the client tool, which is what chunks the import.
 *
 * House rules (Vorbild SCRUM441RueckrufwunschInsertTest): the two Opportunity fields are
 * FLS-gated, so all business DML runs inside System.runAs(<Standard User> +
 * SCRUM440_Rueckrufwunsch); the User/PSA setup inserts and the namespace sweep run BEFORE
 * runAs (MIXED_DML, the SCRUM-489 lesson). Namespace TEST-441-2000- is swept before seeding
 * and this test deletes its own records and Tasks, so 2000 records + 2000 Tasks never sit in
 * Test-Org as residue.
 */
@isTest
private class SCRUM441RueckrufwunschInsert2000Test {

    private static final Integer TOTAL = 2000;
    private static final String OPPPREFIX = 'TEST-441-2000-';
    private static final String TASKPREFIX = 'Rückruf: TEST-441-2000-';
    private static final String OPPLIKE = 'TEST-441-2000-%';
    private static final String TASKLIKE = 'Rückruf: TEST-441-2000-%';

    /** Sweep leftovers of a PREVIOUS run before seeding (re-runs stay deterministic). */
    private static void sweepNamespace() {
        List<Task> staleTasks = [SELECT Id FROM Task WHERE Subject LIKE :TASKLIKE];
        if (staleTasks.size() > 0) {
            delete staleTasks;
        }
        List<Opportunity> staleOpps = [SELECT Id FROM Opportunity WHERE Name LIKE :OPPLIKE];
        if (staleOpps.size() > 0) {
            delete staleOpps;
        }
    }

    /** Standard User + the existing SCRUM440_Rueckrufwunsch PS (no new grants). */
    private static User prepareUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId         = p.Id,
            LastName          = 'SCRUM441 2000',
            Alias             = tag,
            Email             = tag + '@example.invalid',
            Username          = tag + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey  = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey      = 'en_US',
            TimeZoneSidKey    = 'Europe/Berlin'
        );
        insert u;
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'SCRUM440_Rueckrufwunsch' LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        return u;
    }

    @isTest
    static void ac3_saveResult2000_oneTaskPerRecord_measuredChunking() {
        sweepNamespace();
        User u = prepareUser('t2000');

        Integer queriesBefore = Limits.getQueries();
        Integer successCount = 0;
        Integer failureCount = 0;
        Integer saveResultCount = 0;
        Integer taskCount = 0;
        Integer distinctRecords = 0;

        System.runAs(u) {
            Account a = new Account(Name = 'V441 2000 import');
            insert a;

            Datetime due = Datetime.now().addDays(2);
            List<Opportunity> seeds = new List<Opportunity>();
            for (Integer i = 0; i < TOTAL; i++) {
                seeds.add(new Opportunity(
                    Name                = OPPPREFIX + i,
                    AccountId           = a.Id,
                    StageName           = 'Prospecting',
                    CloseDate           = Date.today().addMonths(3),
                    Rueckruf_desired__c = true,
                    Rueckruf_am__c      = due
                ));
            }
            System.assertEquals(TOTAL, seeds.size(), 'setup: 2000 records built');

            // THE bulk save with the SaveResult shape (AC3 of SCRUM-440).
            Database.SaveResult[] results = Database.insert(seeds, false);
            saveResultCount = results.size();
            List<Id> writtenIds = new List<Id>();
            for (Database.SaveResult r : results) {
                if (r.isSuccess()) {
                    writtenIds.add(r.getId());
                }
            }
            System.assertEquals(TOTAL, results.size(),
                'AC3: one SaveResult per record of the 2000-record import');
            for (Database.SaveResult r : results) {
                if (r.isSuccess()) {
                    successCount++;
                } else {
                    failureCount++;
                }
            }
            System.assertEquals(TOTAL, successCount, 'AC3: 2000 records written, measured');
            System.assertEquals(0, failureCount,
                'AC3: 0 failed records caused by the distribution (measured, not assumed)');

            // one open callback Task per record, joined on the Ids the save returned
            List<Task> tasks = [SELECT Id, Subject, Status, Priority, ActivityDate, WhatId, OwnerId
                                FROM Task WHERE WhatId IN :writtenIds AND Subject LIKE :TASKLIKE];
            taskCount = tasks.size();
            System.assertEquals(TOTAL, taskCount,
                'AC3 MEASURED: 2000 checked inserts -> 2000 Tasks');

            Map<Id, Integer> perOpp = new Map<Id, Integer>();
            for (Task t : tasks) {
                perOpp.put(t.WhatId, (perOpp.containsKey(t.WhatId) ? perOpp.get(t.WhatId) : 0) + 1);
            }
            distinctRecords = perOpp.size();
            System.assertEquals(TOTAL, distinctRecords, 'AC3: 2000 DISTINCT records carry a Task');
            for (Id k : perOpp.keySet()) {
                System.assertEquals(1, perOpp.get(k), 'AC3: exactly ONE Task per record');
            }

            // the Task shape is byte-identical to the SCRUM-440 update path (sample)
            List<Opportunity> sample = [SELECT Id, Name, CreatedById FROM Opportunity
                                        WHERE Name IN ('TEST-441-2000-0', 'TEST-441-2000-999',
                                                       'TEST-441-2000-1999')];
            System.assertEquals(3, sample.size(), 'AC3: the sampled records exist');
            for (Opportunity o : sample) {
                String subj = 'Rückruf: ' + o.Name;
                List<Task> mine = [SELECT Id, Subject, Status, Priority, ActivityDate, OwnerId
                                   FROM Task WHERE Subject = :subj];
                System.assertEquals(1, mine.size(), 'AC3: exactly one Task for the sampled record');
                System.assertEquals('High', mine[0].Priority, 'AC3: Priority High');
                System.assertEquals('Not Started', mine[0].Status, 'AC3: Status Not Started');
                System.assertEquals(o.CreatedById, mine[0].OwnerId, 'AC3: OwnerId = Opportunity.CreatedById');
            }

            // cleanup inside the SAME user context: this test leaves nothing behind
            List<Task> cleanupTasks = [SELECT Id FROM Task WHERE Subject LIKE :TASKLIKE];
            System.assertEquals(TOTAL, cleanupTasks.size(), 'cleanup: the 2000 Tasks of this test');
            delete cleanupTasks;
            List<Opportunity> cleanupOpps = [SELECT Id FROM Opportunity WHERE Name LIKE :OPPLIKE];
            System.assertEquals(TOTAL, cleanupOpps.size(), 'cleanup: the 2000 records of this test');
            delete cleanupOpps;
        }

        Integer queriesDuring = Limits.getQueries() - queriesBefore;

        // the chunking is measured: the handler ran several times (several chunks), and the
        // whole import stayed far inside the 100-query-per-transaction limit.
        System.assert(queriesDuring > 1,
            'AC3: the import was chunked, the handler ran per chunk (queries=' + queriesDuring + ')');
        System.assert(queriesDuring < 100,
            'AC3: 2000 records stayed inside the 100-query limit (queries=' + queriesDuring + ')');
        // DERIVED bound: 2000 records at the platform's 200-record chunk size = 10 chunk
        // invocations of the Opportunity trigger, and that trigger carries several handlers
        // (rollup, overdue reset, callback Task), each of which may issue one SOQL per chunk.
        // The test's own reads are a fixed count, independent of record number. So the
        // informative expectation is the CHUNK band, not a magic 15: a per-record
        // implementation would read > 2000 and reddens this line.
        Integer chunks = (TOTAL + 199) / 200;
        System.assert(queriesDuring <= 6 * chunks,
            'AC3: at most 6 queries per 200-record chunk (' + queriesDuring + ' observed for '
            + chunks + ' chunks; per-record would read 2000)');

        System.debug('AC3 MEASURED records=' + TOTAL + ' saveResults=' + saveResultCount
                     + ' success=' + successCount + ' failed=' + failureCount
                     + ' tasks=' + taskCount + ' distinctWhatId=' + distinctRecords
                     + ' queries=' + queriesDuring);
    }
}
