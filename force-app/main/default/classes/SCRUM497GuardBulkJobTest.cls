/**
 * [SCRUM-529 user directive 2026-12-14 -> 497 guard contract]
 * A mass operation over paired accounts must enqueue AT MOST ONE
 * duplicate-notification job per transaction. Before the fix,
 * handleAfterUpdate enqueued one job PER RECORD: 3 paired accounts cost
 * +5 jobs (outer + scoring-service re-write invocations) and a
 * whole-stock recompute died with "Too many queueable jobs added to the
 * queue: 51"; batch/queueable context tolerates max 1 additional enqueue
 * (measured ": 2"), which also killed the Rebuilder chunks.
 *
 * The fixtures here are deliberately the SAME shape the SCRUM-529 bulk
 * test uses, and method 1 proves they really pair — without it the job
 * assertions below could pass with zero pairs detected (vacuous).
 *
 * Prod-Org holds an ACTIVE standard Account Duplicate Rule (Alert on
 * insert): clustered fixtures would throw DUPLICATES_DETECTED there, so
 * every DML carries allowSave (house pattern, SCRUM-526 note).
 * Fixtures roll back with the test — Test-Org storage was measured full
 * on 2026-12-14 (STORAGE_LIMIT_EXCEEDED on a single config row), so no
 * test here may rely on committed data.
 */
@IsTest
private class SCRUM497GuardBulkJobTest {

    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    // 40 clusters x 5 accounts; every cluster shares one website and the
    // names differ by one character — pair material for the guard's
    // within-batch walk (website rule + name edit distance <= 2).
    private static List<Account> clustered(Integer clusters, Integer perCluster) {
        List<Account> out = new List<Account>();
        for (Integer c = 0; c < clusters; c++) {
            for (Integer e = 0; e < perCluster; e++) {
                out.add(new Account(Name = 'TEST-497BULK-C' + c + '-' + e,
                                    Website = 'https://cluster-' + c + '.example.com'));
            }
        }
        return out;
    }

    @IsTest
    static void clusteredFixtures_actuallyPair_withinBatch() {
        List<Account> accs = clustered(40, 5);
        Integer pairs = CustomerDuplicateService.pairsWithinBatch(accs).size();
        System.assert(pairs > 0,
            'clustered fixtures must pair, pairsWithinBatch found ' + pairs
            + ' — if this ever returns 0 the job assertions prove nothing');
    }

    @IsTest
    static void bulkInsertAndUpdate_200PairedAccounts_maxOneJobPerTransaction() {
        List<Account> accs = clustered(40, 5);
        Test.startTest();
        Integer total = Limits.getQueueableJobs();
        // Phase 1: bulk insert of 200 clustered (paired) accounts
        Database.insert(accs, allowSaveOptions());
        Integer p1 = Limits.getQueueableJobs() - total;
        // Phase 2: bulk update of all 200 — relevant field (Industry),
        // the 529 scoring service re-writes every account, which nests a
        // second guard invocation into the SAME transaction
        List<Account> upd = [SELECT Id, Industry FROM Account
                             WHERE Name LIKE 'TEST-497BULK-%'];
        for (Account a : upd) { a.Industry = 'Technology'; }
        Integer before2 = Limits.getQueueableJobs();
        Database.update(upd, allowSaveOptions());
        Integer p2 = Limits.getQueueableJobs() - before2;
        Test.stopTest();

        System.assert(p1 <= 1, 'bulk insert enqueued ' + p1 + ' jobs — max 1 per transaction');
        System.assert(p2 <= 1, 'bulk update enqueued ' + p2 + ' jobs — max 1 per transaction');
        // Non-vacuity across the pair of phases: fixtures proven to pair
        // (method 1, same builder) -> at least one notification must have
        // been enqueued somewhere in this transaction.
        System.assert((p1 + p2) >= 1,
            'paired bulk operation enqueued no notification at all (p1=' + p1
            + ', p2=' + p2 + ') — guard inert?');
        System.assertEquals(200, upd.size(), 'all 200 fixtures were updated');
    }
}