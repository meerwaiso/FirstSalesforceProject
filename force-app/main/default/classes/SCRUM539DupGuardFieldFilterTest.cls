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
                             WHERE Name LIKE 'TEST-539AK1 %'];
        System.assertEquals(50, upd.size(), 'fixture: 50 accounts');
        for (Account a : upd) { a.Description = 'rollup-style write only'; }

        Test.startTest();
        Database.update(upd, allowSaveOptions());
        Test.stopTest();

        System.assertEquals(0, CustomerDuplicateService.guardWorkRuns,
            'AK1: a Description-only update must not run ANY candidate/normalize work');
        System.assertEquals(0, CustomerDuplicateService.guardWorkRecords,
            'AK1: zero records normalized');
        // skip COUNT is not asserted exactly: the SCRUM-529 scoring service
        // re-writes accounts and nests further guard invocations whose
        // records are legitimately irrelevant (SCRUM497GuardBulkJobTest
        // documents the same nesting). Non-vacuity: the guard MUST have run
        // and classified at least the fixture records as irrelevant.
        System.assert(CustomerDuplicateService.guardSkippedRecords >= 50,
            'AK1 non-vacuity: guard ran and skipped >= 50 records, got '
            + CustomerDuplicateService.guardSkippedRecords);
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
                             WHERE Name LIKE 'TEST-539AK1C %'];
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
        // see ak1 note: nested 529 invocations inflate the skip count, so
        // only the non-vacuity floor is asserted; work==0 above is the proof
        System.assert(CustomerDuplicateService.guardSkippedRecords >= 1000,
            'AK1 ac7-shape non-vacuity: skipped >= 1000, got '
            + CustomerDuplicateService.guardSkippedRecords);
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
        // skipped counters are NOT asserted here: the SCRUM-529 scoring
        // service re-writes accounts and nests a second guard invocation
        // (documented in SCRUM497GuardBulkJobTest) whose records are
        // legitimately irrelevant. The AK2 proof is workRuns/workRecords
        // above plus the report job.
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
        // insert-path control via the @TestVisible batch-pairing surface (same
        // normalization/dedupe code the trigger path uses): the pair must
        // still be found — the insert path is untouched by SCRUM-539
        List<CustomerDuplicateRow> ctlRows =
            CustomerDuplicateService.pairsWithinBatch(seed);
        System.assertEquals(1, ctlRows.size(),
            'control: the paired fixture must still pair via the batch surface '
            + '(insert path untouched by 539), got ' + ctlRows.size());

        // now update both with an irrelevant field only
        CustomerDuplicateService.resetGuardState();
        List<Account> upd = [SELECT Id, Industry FROM Account
                             WHERE Name LIKE 'TEST-539AK2N %'];
        System.assertEquals(2, upd.size(),
            'negative control: both pairable accounts must be found (no vacuous pass)');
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

        // make 30 records collide with their sorted neighbour: set Name AND
        // City of the odd-index record equal to the even-index one (Rule A
        // pairs on name+city — same name in different cities would NOT pair)
        List<Account> fresh = [SELECT Id, Name, BillingCity FROM Account
                               WHERE Name LIKE 'TEST-539AK3 %' ORDER BY Name];
        System.assertEquals(300, fresh.size(), 'fixture: 300 accounts found');
        for (Integer i = 0; i < 60; i += 2) {
            fresh.get(i + 1).Name = fresh.get(i).Name;
            fresh.get(i + 1).BillingCity = fresh.get(i).BillingCity;
        }
        // the other 240 are queried but left untouched (no field assignment)

        // The seed INSERT above already consumed the transaction's report-job
        // slot (house SCRUM-529 sharing: "whichever runs first enqueues, the
        // nested one stays silent") — 300 similar-name/same-city accounts pair
        // at insert. Reset before the update phase to isolate ITS detection,
        // exactly as ak2 does; in Prod insert and update are separate
        // transactions, so each may enqueue.
        CustomerDuplicateService.resetGuardState();

        Test.startTest();
        Long cpu0 = Limits.getCpuTime();
        Integer jobsBefore = Limits.getQueueableJobs();
        Database.update(fresh, allowSaveOptions());
        Integer jobsDelta = Limits.getQueueableJobs() - jobsBefore;
        Long cpu1 = Limits.getCpuTime();
        Test.stopTest();

        // 30 records changed (the odd indices of each pair) — the even
        // neighbours keep their values and are found as ORG candidates
        System.assertEquals(30, CustomerDuplicateService.guardWorkRecords,
            'AK3: only the 30 renamed records are relevant');
        System.assert(CustomerDuplicateService.guardSkippedRecords >= 270,
            'AK3: the 270 unchanged records are skipped (floor; nested 529 '
            + 'invocations may add more), got '
            + CustomerDuplicateService.guardSkippedRecords);
        // detection intact: 30 name+city collisions -> exactly ONE report
        // job for the transaction (house SCRUM-497 cap; ak2 proved the
        // mechanism yields exactly 1 for a single collision)
        System.assertEquals(1, jobsDelta,
            'AK3: detection intact — 30 collisions produce one report job, got '
            + jobsDelta);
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
        // MEASURED (run 707WU00001bMaD0): the partial update (Description
        // only) triggered NO candidate work => Trigger.new carries the DB
        // value for fields absent from the update sObject, and the filter
        // skips precisely those. The nested SCRUM-529 scoring rewrite adds
        // further skipped invocations, so skip COUNTS are not asserted.
        // If platform semantics ever flip, this reddens and the filter
        // design must be revisited.
        System.assertEquals(0, CustomerDuplicateService.guardWorkRuns,
            'probe: partial update with no relevant-field change must trigger no work');
        System.debug('SCRUM-539 PROBE partial-sObject semantics: guardWorkRuns='
                     + CustomerDuplicateService.guardWorkRuns
                     + ' guardSkippedRuns=' + CustomerDuplicateService.guardSkippedRuns
                     + ' => Trigger.new carries DB values for unselected fields');
    }
}