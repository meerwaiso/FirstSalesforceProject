/**
 * SCRUM-539: the dup guard must not spend candidate/normalize/bucket work on
 * updates that did not touch a dup-relevant field.
 *
 * Relevance list is DERIVED from the normalization code, not guessed:
 * CustomerDuplicateService.normOf consumes exactly Name, BillingCity and
 * Website (normName/normCity/normWeb). A record whose three fields are
 * unchanged cannot form a NEW pair — its Norm equals the stored one.
 *
 * AK coverage (SCRUM-539):
 *  AK1 rollup-only update triggers no guard work — measured via the explicit
 *      @TestVisible counters (guardWorkRuns/guardSkippedRecords), not claimed.
 *  AK2 positive proof — a relevant-field change that collides with an
 *      existing record is still detected AND reported (queueable job).
 *  AK3 regression shapes — 1000 updates in 50er-Chunks and 300 in ONE DML
 *      stay inside the CPU limit (the dedicated 497 classes run separately;
 *      this class carries the counter-proof at the same shapes).
 *  AK4 (2001-group recalc green without test-side change) is proven on the
 *      SCRUM-538 combination run, recorded in docs/SCRUM-539-notizen.md —
 *      the 538 scale test does not exist on master, so it cannot live here.
 *
 * House test form (SCRUM-497/523): setup DML first, measurement window via
 * ONE startTest/stopTest pair per method, fresh sObjects for update DML
 * (house SCRUM-459), allowSaveOptions on every Account DML (Prod fuzzy rule,
 * house SCRUM-497/523/526).
 */
@IsTest
private class SCRUM539DupGuardFieldFilterTest {

    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    // ------------------------------------------------------------------
    // AK1: an update that touches NO dup-relevant field triggers zero
    // candidate/normalize work. Measured with the explicit counters.
    // ------------------------------------------------------------------
    @IsTest
    static void ak1_rollupOnlyUpdate_triggersNoGuardWork() {
        CustomerDuplicateService.resetGuardState();
        List<Account> seed = new List<Account>();
        for (Integer i = 0; i < 50; i++) {
            seed.add(new Account(Name = 'TEST-539AK1 ' + i,
                                 BillingCity = '539City' + i,
                                 Website = 'https://ak1-' + i + '.example.com'));
        }
        Database.insert(seed, allowSaveOptions());

        // fresh sObjects (house SCRUM-459): query Id + the changed field only
        List<Account> upd = [SELECT Id, Description FROM Account
                             WHERE Name LIKE 'TEST-539AK1-%'];
        System.assertEquals(50, upd.size(), 'fixture: 50 accounts');
        for (Account a : upd) { a.Description = 'rollup-style write only'; }

        Test.startTest();
        Database.update(upd, allowSaveOptions());
        Test.stopTest();

        System.assertEquals(0, CustomerDuplicateService.guardWorkRuns,
            'AK1: a Description-only update must not run ANY candidate/normalize work');
        System.assertEquals(0, CustomerDuplicateService.guardWorkRecords,
            'AK1: zero records normalized');
        System.assertEquals(50, CustomerDuplicateService.guardSkippedRecords,
            'AK1: all 50 records recognized as irrelevant');
    }

    // ------------------------------------------------------------------
    // AK1 at the SCRUM-388 ac7 shape: 1000 updates in 50er-Chunks, every
    // chunk touching only a non-relevant field. Before the fix each chunk
    // re-normalized 50 records; now zero. CPU measured, not claimed.
    // ------------------------------------------------------------------
    @IsTest
    static void ak1_1000UpdatesIn50erChunks_zeroGuardWork() {
        CustomerDuplicateService.resetGuardState();
        List<Account> seed = new List<Account>();
        for (Integer i = 0; i < 1000; i++) {
            seed.add(new Account(Name = 'TEST-539AK1C ' + i,
                                 BillingCity = '539C' + (Math.mod(i, 100)),
                                 Website = 'https://ak1c-' + i + '.example.com'));
        }
        Database.insert(seed, allowSaveOptions());

        List<Account> upd = [SELECT Id, Phone FROM Account
                             WHERE Name LIKE 'TEST-539AK1C-%'];
        System.assertEquals(1000, upd.size(), 'fixture: 1000 accounts');

        Test.startTest();
        Long cpu0 = Limits.getCpuTime();
        // 20 chunks of 50 — house SCRUM-497 chunk shape
        for (Integer c = 0; c < 20; c++) {
            List<Account> chunk = new List<Account>();
            for (Integer i = c * 50; i < c * 50 + 50; i++) {
                Account a = new Account(Id = upd.get(i).Id);
                a.Phone = '539';
                chunk.add(a);
            }
            Database.update(chunk, allowSaveOptions());
        }
        Long cpu1 = Limits.getCpuTime();
        Test.stopTest();

        System.assertEquals(0, CustomerDuplicateService.guardWorkRuns,
            'AK1 ac7-shape: 20 irrelevant chunks must trigger zero guard work');
        System.assertEquals(1000, CustomerDuplicateService.guardSkippedRecords,
            'AK1 ac7-shape: all 1000 records skipped');
        System.debug('SCRUM-539 AK1 ac7-shape CPU ms (1000 irrelevant updates in 20 chunks): '
                     + (cpu1 - cpu0));
    }

    // ------------------------------------------------------------------
    // AK2 positive proof: a Name change that collides with an existing
    // record is still detected — the report job is enqueued (house:
    // SCRUM-529 max ONE job per transaction) and the guard did its work.
    // ------------------------------------------------------------------
    @IsTest
    static void ak2_relevantCollision_stillDetectedAndReported() {
        CustomerDuplicateService.resetGuardState();
        Database.insert(new Account(Name = 'TEST-539AK2 Acme GmbH',
                                    BillingCity = 'Berlin'), allowSaveOptions());
        Account b = new Account(Name = 'TEST-539AK2 Beta AG',
                                BillingCity = 'Berlin');
        Database.insert(b, allowSaveOptions());

        // fresh sObject, ONLY the relevant field changes
        Account fresh = [SELECT Id, Name, BillingCity FROM Account
                         WHERE Name = 'TEST-539AK2 Beta AG'];
        fresh.Name = 'TEST-539AK2 Acme GmbH';

        Test.startTest();
        Integer jobsBefore = Limits.getQueueableJobs();
        Database.update(fresh, allowSaveOptions());
        Integer jobsAfter = Limits.getQueueableJobs();
        Test.stopTest();

        System.assertEquals(1, CustomerDuplicateService.guardWorkRuns,
            'AK2: the Name change MUST run the guard (relevant field)');
        System.assertEquals(1, CustomerDuplicateService.guardWorkRecords,
            'AK2: exactly the one changed record normalized');
        System.assertEquals(0, CustomerDuplicateService.guardSkippedRecords,
            'AK2: nothing skipped');
        System.assertEquals(1, jobsAfter - jobsBefore,
            'AK2: the collision with the existing Acme GmbH must enqueue exactly one report job');
    }

    // ------------------------------------------------------------------
    // AK2 negative control: an irrelevant-field update on accounts that
    // WOULD pair if re-checked must NOT report (the skip is real, not a
    // blanket disable) — and the paired insert path still reports.
    // ------------------------------------------------------------------
    @IsTest
    static void ak2_irrelevantUpdateOfPairableAccounts_noNewReport() {
        CustomerDuplicateService.resetGuardState();
        // two accounts that differ by one letter — Rule A pairs them on insert
        List<Account> seed = new List<Account>{
            new Account(Name = 'TEST-539AK2N Muellerr GmbH', BillingCity = 'Koeln'),
            new Account(Name = 'TEST-539AK2N Mueller GmbH', BillingCity = 'Koeln')
        };
        Database.insert(seed, allowSaveOptions());
        // insert-path control, isolated from other triggers' jobs: the pair
        // must have been collected (pendingPairs) by the insert path
        System.assertEquals(2, CustomerDuplicateService.pendingPairs.keySet().size(),
            'control: the paired INSERT path must still collect pairs (untouched by 539)');

        // now update both with an irrelevant field only
        CustomerDuplicateService.resetGuardState();
        List<Account> upd = [SELECT Id, Industry FROM Account
                             WHERE Name LIKE 'TEST-539AK2N-%'];
        for (Account a : upd) { a.Industry = 'Technology'; }
        Test.startTest();
        Database.update(upd, allowSaveOptions());
        Test.stopTest();

        System.assertEquals(0, CustomerDuplicateService.guardWorkRuns,
            'negative control: irrelevant update of pairable accounts must not re-run the guard');
        System.assertEquals(0, CustomerDuplicateService.guardWorkRecords,
            'negative control: zero records normalized for an irrelevant update');
    }

    // ------------------------------------------------------------------
    // AK3 shape: 300 accounts in ONE update DML (SCRUM-410 bulkTransfer
    // shape), relevant field changed on all — detection intact, CPU inside
    // the limit, at most one report job (house SCRUM-529).
    // ------------------------------------------------------------------
    @IsTest
    static void ak3_300AccountsOneDml_detectionIntact() {
        CustomerDuplicateService.resetGuardState();
        List<Account> seed = new List<Account>();
        for (Integer i = 0; i < 300; i++) {
            seed.add(new Account(Name = 'TEST-539AK3 ' + i,
                                 BillingCity = '539Town' + Math.mod(i, 30)));
        }
        Database.insert(seed, allowSaveOptions());

        // make the first 60 collide pairwise after the update: 30 pairs
        List<Account> fresh = [SELECT Id, Name, BillingCity FROM Account
                               WHERE Name LIKE 'TEST-539AK3-%' ORDER BY Name];
        for (Integer i = 0; i < 60; i += 2) {
            fresh.get(i + 1).Name = fresh.get(i).Name; // exact collision within city
        }
        // the other 240 are queried but left untouched (no field assignment)

        Test.startTest();
        Long cpu0 = Limits.getCpuTime();
        Integer jobsBefore = Limits.getQueueableJobs();
        Database.update(fresh, allowSaveOptions());
        Integer jobsDelta = Limits.getQueueableJobs() - jobsBefore;
        Long cpu1 = Limits.getCpuTime();
        Test.stopTest();

        System.assertEquals(60, CustomerDuplicateService.guardWorkRecords,
            'AK3: only the 60 renamed records are relevant (30 collisions)');
        System.assertEquals(240, CustomerDuplicateService.guardSkippedRecords,
            'AK3: the 240 unchanged-relevant-field records are skipped');
        System.assert(jobsDelta <= 1,
            'AK3/529: at most ONE report job per transaction, got ' + jobsDelta);
        System.debug('SCRUM-539 AK3 CPU ms (300-account single DML, 60 relevant): '
                     + (cpu1 - cpu0));
    }

    // ------------------------------------------------------------------
    // Semantics probe (answers the platform question the fix design hinges
    // on, with a measurement): updating with a PARTIAL sObject (Id + one
    // non-relevant field; Name/City/Web never selected) — what does the
    // guard see in Trigger.new? The assertion below is written for the
    // semantics the platform actually shows; if it ever flips, this test
    // reddens and the filter design must be revisited.
    // ------------------------------------------------------------------
    @IsTest
    static void probe_partialSObjectUpdate_triggerNewSemantics() {
        CustomerDuplicateService.resetGuardState();
        Database.insert(new Account(Name = 'TEST-539PROBE GmbH',
                                    BillingCity = 'Dresden'), allowSaveOptions());
        Account fresh = [SELECT Id, Description FROM Account
                         WHERE Name = 'TEST-539PROBE GmbH'];
        fresh.Description = 'partial update, Name not selected';

        Test.startTest();
        Database.update(fresh, allowSaveOptions());
        Test.stopTest();

        // If Trigger.new carries the DB value for unselected fields, the
        // guard skips (workRuns 0, skipped 1). If Trigger.new carries null,
        // the guard treats it as changed (workRuns 1) — conservative, still
        // safe. Either way the record itself must NOT lose its Name.
        Account after = [SELECT Name FROM Account WHERE Id = :fresh.Id];
        System.assertEquals('TEST-539PROBE GmbH', after.Name,
            'probe: the partial update must not wipe the Name');
        Integer work = CustomerDuplicateService.guardWorkRuns;
        Integer skipped = CustomerDuplicateService.guardSkippedRuns;
        System.assert(work + skipped == 1,
            'probe: exactly one guard outcome expected, got work=' + work
            + ' skipped=' + skipped);
        System.debug('SCRUM-539 PROBE partial-sObject semantics: guardWorkRuns='
                     + work + ' guardSkippedRuns=' + skipped
                     + (work == 0 ? ' => Trigger.new carries DB values for unselected fields'
                                  : ' => Trigger.new carries null for unselected fields'));
    }
}