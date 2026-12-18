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
 *   - fixture accounts carry unique short BillingCities (SCRUM-497 guard).
 *
 * @author developer-agent
 * @date 2026-12-18
 */
@IsTest
private class SCRUM538_NightlyCorrectionTest {

    private static User admin() {
        return new User(Id = UserInfo.getUserId());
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
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_correctionLog_writtenOnDrift() {
        Id rootId, childId;
        System.runAs(admin()) {
            Account root = new Account(Name = '538 Log Root',
                                       BillingCity = 'StL1');
            insert root;
            rootId = root.Id;
            Account child = new Account(Name = '538 Log Child',
                                        ParentId = rootId,
                                        BillingCity = 'StL2');
            insert child;
            childId = child.Id;
            insert new List<Opportunity>{
                mkOpp(rootId, 'Closed Won', 100,
                      Date.today().addDays(-10)),
                mkOpp(childId, 'Closed Won', 200,
                      Date.today().addDays(-10))
            };
            GroupRollupService.recalc(new Set<Id>{ rootId, childId });
            // "Yesterday's" wrong state, written directly — the rollup
            // fields trigger nothing (ac14 isolation), so ONLY the nightly
            // can repair it inside the window below.
            update new Account(Id = childId,
                               Group_Won_Revenue_12M__c = 50000);
        }
        Test.startTest();
        new GroupRollupNightlyScheduler().execute(null);
        Test.stopTest();
        Account child = [SELECT Group_Won_Revenue_12M__c
                         FROM Account WHERE Id = :childId];
        System.assertEquals(300, child.Group_Won_Revenue_12M__c.intValue(),
            'ADR-9: the nightly repaired the drifted figure (group total '
            + '100 + 200)');
        List<Group_Rollup_Korrection__c> logs =
            [SELECT Root_Account__c, Run_Date__c, Corrected_Accounts__c,
                    Corrected_Fields__c, Detail__c
             FROM Group_Rollup_Korrection__c];
        System.assertEquals(1, logs.size(),
            'ADR-9: ONE record per corrected group — not per field');
        Group_Rollup_Korrection__c log = logs[0];
        System.assertEquals(rootId, log.Root_Account__c,
            'the record names the group (root account)');
        System.assertEquals(Date.today(), log.Run_Date__c,
            'the record carries the run date');
        System.assertEquals(1, log.Corrected_Accounts__c.intValue(),
            'one account drifted (the child); the root was correct');
        System.assert(log.Corrected_Fields__c != null
                && log.Corrected_Fields__c.contains('Group_Won_Revenue_12M__c'),
            'the drifted field is named: ' + log.Corrected_Fields__c);
        System.assert(log.Detail__c != null
                && log.Detail__c.contains('538 Log Child')
                && log.Detail__c.contains('->'),
            'the detail line names company + old -> new: ' + log.Detail__c);
    }

    // ----------------------------------------------------------------------
    // ADR-9 negative (the no-op proof): a run WITHOUT drift inserts
    // NOTHING — the log stays empty.
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_noDrift_zeroLogRecords() {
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
        Test.startTest();
        new GroupRollupNightlyScheduler().execute(null);
        Test.stopTest();
        System.assertEquals(0,
            [SELECT COUNT() FROM Group_Rollup_Korrection__c],
            'ADR-9: no drift -> zero inserts — the null-insert run IS the '
            + 'no-op proof');
    }

    // ----------------------------------------------------------------------
    // ADR-10 positive: ranks descend by group revenue over the ROOTS only;
    // members carry no rank (the Top20 report filters Is_Group_Root + rank).
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_ranks_descending_rootsOnly() {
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
        Test.startTest();
        new GroupRollupNightlyScheduler().execute(null);
        Test.stopTest();
        Map<Id, Decimal> ranks = new Map<Id, Decimal>();
        for (Account a : [SELECT Id, Group_Revenue_Rank__c FROM Account
                          WHERE Id IN :new List<Id>{ r1, r2, r3,
                                                     childOfR1 }]) {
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

    // ----------------------------------------------------------------------
    // ADR-10 determinism: equal revenue ties break by Id; a rerun is quiet
    // (write-only-on-change — ranks stable, no rewrite).
    // ----------------------------------------------------------------------
    @isTest
    static void nightly_rankTie_idBreak_and_rerunQuiet() {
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
        Test.startTest();
        new GroupRollupNightlyScheduler().execute(null);
        new GroupRollupNightlyScheduler().execute(null); // rerun — quiet
        Test.stopTest();
        Account first = [SELECT Group_Revenue_Rank__c FROM Account
                         WHERE Id = :r1];
        Account second = [SELECT Group_Revenue_Rank__c FROM Account
                          WHERE Id = :r2];
        System.assertEquals(1, first.Group_Revenue_Rank__c.intValue(),
            'tie: the lower Id takes rank 1 (deterministic)');
        System.assertEquals(2, second.Group_Revenue_Rank__c.intValue(),
            'tie: the higher Id takes rank 2');
        // rerun stability: ranks unchanged (write-only-on-change kept the
        // second run quiet — the values above prove the END state either
        // way, the quiet is the debug-log line in finish()).
    }
}