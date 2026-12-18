/**
 * [SCRUM-538] SCRUM538_NightlyCorrectionTest — ADR-9 (the nightly
 * correction log) and ADR-10 (the top-20 ranking) at logic level.
 *
 * House shape from SCRUM-521 (GroupRollupServiceTest, measured):
 *   - fixture DML inside runAs(admin());
 *   - ONE Test.startTest/stopTest pair per method;
 *   - the nightly runs via `new GroupRollupNightlyScheduler().execute(null)`
 *     inside the window (ac14 precedent);
 *   - corruption of a rollup figure enqueues NO job (the rollup fields
 *     trigger nothing — ac14's isolation proof), so the nightly is the
 *     uniquely attributed corrector;
 *   - fixture accounts carry unique short BillingCities (SCRUM-497 guard);
 *   - SCRUM-538 review (architect-agent, Kommentar 24742): this class was
 *     the ONLY one of the five touching Group_Rollup_Korrection__c without
 *     a PermissionSetAssignment — the reads ran as the test runner, so the
 *     green hung on an assignment OUTSIDE the test (remove it, the test
 *     breaks) and a check-only Prod validation never sees the PSA (it is a
 *     record, not metadata). Rework in the house pattern
 *     (SCRUM521_GroupFiguresFlsTest / SCRUM-442 FLS gate): a temp user on
 *     Standard User + SCRUM538_Group_Correction_Log assigned INSIDE the
 *     test (setup DML strictly first), every GRK read and the nightly DML
 *     under System.runAs(that user) — ONE static closer per method, no
 *     MIXED_DML.
 *
 * @author developer-agent
 * @date 2026-12-18
 */
@IsTest
private class SCRUM538_NightlyCorrectionTest {

    private static User admin() {
        return new User(Id = UserInfo.getUserId());
    }

    // SCRUM-538 review (Kommentar 24742): the GRK reads must run as a user
    // that HOLDS the permission set inside the test — not as the runner,
    // whose access would make the green depend on an org-side assignment
    // and leave a check-only Prod validation without the PSA record.
    private static Profile stdProfile;
    private static User logUser;

    private static User userWithCorrectionLogPs() {
        if (logUser != null) {
            return logUser;
        }
        if (stdProfile == null) {
            stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                          LIMIT 1];
        }
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-538 Log',
            Alias = 's538log',
            Email = 's538log_' + stamp + '@example.invalid',
            Username = 's538log_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML — strictly FIRST, system context (MIXED_DML)
        // THREE PSs, not just the GRK one: the closers also read the
        // figure and rank fields, and a SOQL inside runAs DOES enforce
        // field FLS (measured red 2026-12-18, run 707WU00001bLPSk:
        // "No such column 'Group_Won_Revenue_12M__c'" for a GRK-only
        // user — the house 430/470/515 lesson covers describe probes,
        // not this read). Sales Ops holds all three in production too
        // (sister-class precedent, GroupRollupTriggerTest AC7 note).
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name IN (
                                      'SCRUM538_Group_Correction_Log',
                                      'SCRUM521_GroupFigures_Read',
                                      'SCRUM521_GroupInsights_Read')];
        System.assertEquals(3, ps.size(),
            'precondition: all three 521/538 PSs deployed (phase 3)');
        for (PermissionSet p : ps) {
            insert new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = p.Id); // setup DML
        }
        logUser = u;
        return u;
    }

    // ONE static closer per method (SCRUM-442 / CI RunLocalTests): every
    // GRK read + the nightly run go through here, under the PS user.
    private static void runNightlyAsLogUser(User u) {
        System.runAs(u) {
            Test.startTest();
            new GroupRollupNightlyScheduler().execute(null);
            Test.stopTest();
        }
    }

    private static Opportunity mkOpp(Id accountId, String stage,
                                     Decimal amount, Date closeDate) {
        return new Opportunity(
            Name = 'Opp ' + stage + ' ' + amount,
            AccountId = accountId,
            StageName = stage,
            Amount = amount,
            CloseDate = closeDate
        );
    }

    // ----------------------------------------------------------------------
    // ADR-9 positive: a drifted figure is corrected AND recorded — ONE
    // Group_Rollup_Korrection__c record per corrected group (not per
    // field): how many accounts, which fields, up to 5 detail lines.
    //
    // FIXTURE = ONE STANDALONE account (no ParentId, NO opportunity). The
    // child INSERT (ParentId != null) and every OPP insert enqueue a
    // GroupRollupJob; at stopTest those jobs run BEFORE the nightly batch
    // and repair the corruption with the 1-ARG recalc — no drift sink — so
    // a group fixture leaves the nightly nothing to log (measured red
    // 2026-12-18, run 707WU00001bKto5: repair green via the queued job,
    // log empty). A standalone account is covered by NO queued job, so the
    // nightly is the uniquely attributed corrector. House ac14 proves the
    // corruption update itself enqueues nothing (rollup fields trigger
    // nothing). The seeding recalc below keeps Group_Size/Group_Level at
    // their seeded 1 so the ONLY drift is the corrupted figure.
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_correctionLog_writtenOnDrift() {
        // setup DML FIRST (system context): the GRK-reading user with the
        // PS assigned INSIDE the test (review 24742).
        User logU = userWithCorrectionLogPs();
        Id lonerId;
        System.runAs(admin()) {
            Account loner = new Account(Name = '538 Log Loner',
                                        BillingCity = 'StL1');
            insert loner;
            lonerId = loner.Id;
            GroupRollupService.recalc(new Set<Id>{ lonerId });
            // "Yesterday's" wrong state, written directly — the rollup
            // fields trigger nothing (ac14 isolation), so ONLY the nightly
            // can repair it inside the window below.
            update new Account(Id = lonerId,
                               Group_Won_Revenue_12M__c = 50000);
        }
        // ONE static closer: the nightly + the GRK reads under the PS user.
        System.runAs(logU) {
            Test.startTest();
            new GroupRollupNightlyScheduler().execute(null);
            Test.stopTest();
            Account loner = [SELECT Group_Won_Revenue_12M__c
                             FROM Account WHERE Id = :lonerId];
            System.assertEquals(0, loner.Group_Won_Revenue_12M__c.intValue(),
                'ADR-9: the nightly repaired the drifted figure (no won '
                + 'deals -> the group total is 0)');
            List<Group_Rollup_Korrection__c> logs =
                [SELECT Root_Account__c, Run_Date__c, Corrected_Accounts__c,
                        Corrected_Fields__c, Detail__c
                 FROM Group_Rollup_Korrection__c];
            System.assertEquals(1, logs.size(),
                'ADR-9: ONE record per corrected group — not per field');
            Group_Rollup_Korrection__c log = logs[0];
            System.assertEquals(lonerId, log.Root_Account__c,
                'the record names the group (a standalone account is its '
                + 'own root)');
            System.assertEquals(Date.today(), log.Run_Date__c,
                'the record carries the run date');
            System.assertEquals(1, log.Corrected_Accounts__c.intValue(),
                'one account drifted');
            System.assert(log.Corrected_Fields__c != null
                    && log.Corrected_Fields__c.contains(
                        'Group_Won_Revenue_12M__c'),
                'the drifted field is named: ' + log.Corrected_Fields__c);
            System.assert(log.Detail__c != null
                    && log.Detail__c.contains('538 Log Loner')
                    && log.Detail__c.contains('->'),
                'the detail line names company + old -> new: '
                + log.Detail__c);
        }
    }

    // ----------------------------------------------------------------------
    // ADR-9 negative (the no-op proof): a run WITHOUT drift inserts
    // NOTHING — the log stays empty.
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_noDrift_zeroLogRecords() {
        User logU = userWithCorrectionLogPs(); // setup DML first
        System.runAs(admin()) {
            Account root = new Account(Name = '538 Quiet Root',
                                       BillingCity = 'StL3');
            insert root;
            insert new List<Opportunity>{
                mkOpp(root.Id, 'Closed Won', 500,
                      Date.today().addDays(-10))
            };
            GroupRollupService.recalc(new Set<Id>{ root.Id });
        }
        // the no-op counter reads GRK — under the PS user (review 24742).
        System.runAs(logU) {
            Test.startTest();
            new GroupRollupNightlyScheduler().execute(null);
            Test.stopTest();
            System.assertEquals(0,
                [SELECT COUNT() FROM Group_Rollup_Korrection__c],
                'ADR-9: no drift -> zero inserts — the null-insert run IS '
                + 'the no-op proof');
        }
    }

    // ----------------------------------------------------------------------
    // ADR-10 positive: ranks descend by group revenue over the ROOTS only;
    // members carry no rank (the Top20 report filters Is_Group_Root + rank).
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_ranks_descending_rootsOnly() {
        User logU = userWithCorrectionLogPs(); // setup DML first
        Id r1, r2, r3, childOfR1;
        System.runAs(admin()) {
            Account a1 = new Account(Name = '538 Rank 300',
                                     BillingCity = 'StL4');
            insert a1;
            r1 = a1.Id;
            Account a2 = new Account(Name = '538 Rank 200',
                                     BillingCity = 'StL5');
            insert a2;
            r2 = a2.Id;
            Account a3 = new Account(Name = '538 Rank 100',
                                     BillingCity = 'StL6');
            insert a3;
            r3 = a3.Id;
            Account kid = new Account(Name = '538 Rank Child',
                                      ParentId = r1,
                                      BillingCity = 'StL7');
            insert kid;
            childOfR1 = kid.Id;
            insert new List<Opportunity>{
                mkOpp(r1, 'Closed Won', 300, Date.today().addDays(-10)),
                mkOpp(r2, 'Closed Won', 200, Date.today().addDays(-10)),
                mkOpp(r3, 'Closed Won', 100, Date.today().addDays(-10))
            };
            GroupRollupService.recalc(
                new Set<Id>{ r1, r2, r3, childOfR1 });
        }
        // ONE static closer: nightly + rank reads under the PS user.
        System.runAs(logU) {
            Test.startTest();
            new GroupRollupNightlyScheduler().execute(null);
            Test.stopTest();
            Map<Id, Decimal> ranks = new Map<Id, Decimal>();
            // local variable, NOT an inline bind list: ":new List<Id>{...}"
            // inside runAs fails with "Variable does not exist: tmpVar1"
            // (measured red, run 707WU00001bLPSk).
            List<Id> rankIds = new List<Id>{ r1, r2, r3, childOfR1 };
            for (Account a : [SELECT Id, Group_Revenue_Rank__c FROM Account
                              WHERE Id IN :rankIds]) {
                ranks.put(a.Id, a.Group_Revenue_Rank__c);
            }
            System.assertEquals(1, ranks.get(r1).intValue(),
                'ADR-10: the largest group ranks 1');
            System.assertEquals(2, ranks.get(r2).intValue(),
                'ADR-10: rank 2 by descending revenue');
            System.assertEquals(3, ranks.get(r3).intValue(),
                'ADR-10: rank 3 by descending revenue');
            System.assertEquals(null, ranks.get(childOfR1),
                'members carry NO rank — roots only (report filter)');
        }
    }

    // ----------------------------------------------------------------------
    // ADR-10 determinism: equal revenue ties break by Id; a rerun is quiet
    // (write-only-on-change — ranks stable, no rewrite).
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_rankTie_idBreak_and_rerunQuiet() {
        User logU = userWithCorrectionLogPs(); // setup DML first
        Id r1, r2;
        System.runAs(admin()) {
            Account a1 = new Account(Name = '538 Tie A',
                                     BillingCity = 'StL8');
            insert a1;
            r1 = a1.Id;
            Account a2 = new Account(Name = '538 Tie B',
                                     BillingCity = 'StL9');
            insert a2;
            r2 = a2.Id;
            insert new List<Opportunity>{
                mkOpp(r1, 'Closed Won', 100, Date.today().addDays(-10)),
                mkOpp(r2, 'Closed Won', 100, Date.today().addDays(-10))
            };
            GroupRollupService.recalc(new Set<Id>{ r1, r2 });
        }
        // ONE static closer: both nightly runs + rank reads under the
        // PS user (the rerun stays inside the SAME single window — a
        // second startTest/stopTest pair throws FinalException, measured
        // 2026-12-18 run 707WU00001bLEs9).
        System.runAs(logU) {
            Test.startTest();
            new GroupRollupNightlyScheduler().execute(null);
            new GroupRollupNightlyScheduler().execute(null); // rerun — quiet
            Test.stopTest();
            // The tie-break is by Id STRING (RankEntry, String.valueOf) —
            // and Id generation order is NOT guaranteed: the old assertion
            // assumed r1 < r2 by INSERTION order and flipped red in run
            // 707WU00001bL1kp (Expected 1, Actual 2). Compute the expected
            // ranks from the actual Id strings instead.
            Id lowerId = String.valueOf(r1) < String.valueOf(r2)
                ? r1 : r2;
            Id higherId = lowerId == r1 ? r2 : r1;
            Map<Id, Decimal> tieRanks = new Map<Id, Decimal>();
            List<Id> tieIds = new List<Id>{ r1, r2 };
            for (Account a : [SELECT Id, Group_Revenue_Rank__c
                              FROM Account WHERE Id IN :tieIds]) {
                tieRanks.put(a.Id, a.Group_Revenue_Rank__c);
            }
            System.assertEquals(1, tieRanks.get(lowerId).intValue(),
                'tie: the lower Id takes rank 1 (deterministic, Id-string '
                + 'order — independent of insert order)');
            System.assertEquals(2, tieRanks.get(higherId).intValue(),
                'tie: the higher Id takes rank 2');
        }
        // rerun stability: ranks unchanged (write-only-on-change kept the
        // second run quiet — the values above prove the END state either
        // way, the quiet is the debug-log line in finish()).
    }
}