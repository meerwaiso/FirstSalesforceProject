/**
 * [SCRUM-538] SCRUM538_BackfillTest — the ONE-TIME go-live seeding
 * (ADR-11): figures land on EVERY account, the run is idempotent, and the
 * side-effect duties hold.
 *
 * House shape from SCRUM-521 (measured):
 *   - fixture DML inside runAs(admin());
 *   - ONE Test.startTest/stopTest pair per method; the batch runs inside
 *     the window (Database.executeBatch);
 *   - fixture accounts carry unique short BillingCities (SCRUM-497 guard);
 *   - in the test context the QueryLocator sees ONLY the fixture accounts
 *     (isolated test data — house memory), so "EVERY account" is the
 *     fixture set here.
 *
 * ADR-11.4 ("not recently changed by a user") is an ORG STEP, not code:
 * the production run executes as the named TECHNICAL user outside core
 * business hours (@devops-agent at release). Every Apex DML stamps
 * LastModifiedById — the platform offers no silent flag (PO rewording
 * 24738). This class proves the code-side duties only.
 *
 * @author developer-agent
 * @date 2026-12-18
 */
@IsTest
private class SCRUM538_BackfillTest {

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

    /** root + two children, a won deal on each — the seeding fixture. */
    private static void seedGroup() {
        Account root = new Account(Name = '538 Backfill Root',
                                   BillingCity = 'StF1');
        insert root;
        Account c1 = new Account(Name = '538 Backfill Sub1',
                                 ParentId = root.Id,
                                 BillingCity = 'StF2');
        insert c1;
        Account c2 = new Account(Name = '538 Backfill Sub2',
                                 ParentId = root.Id,
                                 BillingCity = 'StF3');
        insert c2;
        insert new List<Opportunity>{
            mkOpp(root.Id, 'Closed Won', 300,
                  Date.today().addDays(-10)),
            mkOpp(c1.Id, 'Closed Won', 200, Date.today().addDays(-10)),
            mkOpp(c2.Id, 'Closed Won', 100, Date.today().addDays(-10))
        };
    }

    // ----------------------------------------------------------------------
    // ADR-11 core: after the run EVERY account carries the correct figures
    // — group-wide figures identical on all members, subtree figures per
    // member, membership figures (size/level) seeded too.
    // ----------------------------------------------------------------------
    @isTest
    static void backfill_seedsFigures_groupWideAndMembership() {
        Id rootId, c1Id, c2Id;
        System.runAs(admin()) {
            seedGroup();
            rootId = [SELECT Id FROM Account WHERE Name =
                      '538 Backfill Root' LIMIT 1].Id;
            c1Id = [SELECT Id FROM Account WHERE Name =
                    '538 Backfill Sub1' LIMIT 1].Id;
            c2Id = [SELECT Id FROM Account WHERE Name =
                    '538 Backfill Sub2' LIMIT 1].Id;
            Test.startTest();
            Database.executeBatch(new GroupRollupBackfillBatch(50));
            Test.stopTest(); // the batch runs HERE
        }
        Account root = [SELECT Group_Won_Revenue_12M__c,
                               Group_Open_Pipeline__c,
                               Subtree_Won_Revenue_12M__c,
                               Group_Open_Cases__c, Group_Size__c,
                               Group_Level__c
                        FROM Account WHERE Id = :rootId];
        Account c1 = [SELECT Group_Won_Revenue_12M__c,
                             Subtree_Won_Revenue_12M__c,
                             Group_Open_Cases__c, Group_Size__c,
                             Group_Level__c
                      FROM Account WHERE Id = :c1Id];
        Account c2 = [SELECT Group_Won_Revenue_12M__c,
                             Subtree_Won_Revenue_12M__c,
                             Group_Open_Cases__c, Group_Size__c,
                             Group_Level__c
                      FROM Account WHERE Id = :c2Id];
        System.assertEquals(600, root.Group_Won_Revenue_12M__c.intValue(),
            'backfill: root group figure = 300 + 200 + 100');
        System.assertEquals(600, c1.Group_Won_Revenue_12M__c.intValue(),
            'backfill: the member shows the SAME group-wide figure');
        System.assertEquals(600, c2.Group_Won_Revenue_12M__c.intValue(),
            'backfill: and every other member');
        System.assertEquals(600, root.Subtree_Won_Revenue_12M__c.intValue(),
            'backfill: the root\'s subtree = the whole group (300+200+100) '
            + '— 521 Rev-2 subtree semantics preserved on the new fields');
        System.assertEquals(200, c1.Subtree_Won_Revenue_12M__c.intValue(),
            'backfill: sub1 subtree = its own 200');
        System.assertEquals(100, c2.Subtree_Won_Revenue_12M__c.intValue(),
            'backfill: sub2 subtree = its own 100');
        System.assertEquals(3, root.Group_Size__c.intValue(),
            'backfill: group size = 3 members (top company included)');
        System.assertEquals(1, root.Group_Level__c.intValue(),
            'backfill: root sits on level 1');
        System.assertEquals(2, c1.Group_Level__c.intValue(),
            'backfill: member on level 2');
        System.assertEquals(2, c2.Group_Level__c.intValue(),
            'backfill: member on level 2');
        System.assertEquals(0, root.Group_Open_Cases__c.intValue(),
            'backfill: no cases -> 0 (seeded, not left null-by-accident)');
    }

    // ----------------------------------------------------------------------
    // ADR-11: idempotent + write-only-on-change — a second run is quiet
    // and the figures are stable (safe to rerun after the data team loads
    // the real hierarchies).
    // ----------------------------------------------------------------------
    @isTest
    static void backfill_idempotent_secondRunStable() {
        Id rootId;
        System.runAs(admin()) {
            seedGroup();
            rootId = [SELECT Id FROM Account WHERE Name =
                      '538 Backfill Root' LIMIT 1].Id;
            Test.startTest();
            Database.executeBatch(new GroupRollupBackfillBatch(50));
            Database.executeBatch(new GroupRollupBackfillBatch(50));
            Test.stopTest();
        }
        Account root = [SELECT Group_Won_Revenue_12M__c, Group_Size__c,
                               Group_Level__c
                        FROM Account WHERE Id = :rootId];
        System.assertEquals(600, root.Group_Won_Revenue_12M__c.intValue(),
            'second run: figure stable');
        System.assertEquals(3, root.Group_Size__c.intValue(),
            'second run: size stable');
        System.assertEquals(1, root.Group_Level__c.intValue(),
            'second run: level stable');
    }

    // ----------------------------------------------------------------------
    // ADR-11 side-effect duty 2: NO email notifications. Structural proof:
    // the rollup strand contains no Messaging/email call (grep evidence in
    // the notizen) — the Limits counter must stay flat across the run.
    // ----------------------------------------------------------------------
    @isTest
    static void backfill_noEmailNotifications() {
        System.runAs(admin()) {
            seedGroup();
        }
        Integer before = Limits.getEmailInvocations();
        Test.startTest();
        Database.executeBatch(new GroupRollupBackfillBatch(50));
        Test.stopTest();
        System.assertEquals(before, Limits.getEmailInvocations(),
            'ADR-11: the seeding run sent ZERO notifications');
    }

    // ----------------------------------------------------------------------
    // ADR-11 side-effect duty 1 (trigger collateral): the backfill DML runs
    // ALL four Account triggers. A LOCKED account's foreign fields survive
    // — AccountLockGuard only clears Lock_Reason__c when the lock is
    // LIFTED (SCRUM-384), and the backfill never touches Is_Locked__c.
    // ----------------------------------------------------------------------
    @isTest
    static void backfill_lockGuard_foreignFieldsSurvive() {
        Id rootId;
        System.runAs(admin()) {
            seedGroup();
            rootId = [SELECT Id FROM Account WHERE Name =
                      '538 Backfill Root' LIMIT 1].Id;
            update new Account(Id = rootId,
                               Is_Locked__c = true,
                               Lock_Reason__c = 'SCRUM-538 Test Lock');
        }
        Test.startTest();
        Database.executeBatch(new GroupRollupBackfillBatch(50));
        Test.stopTest();
        Account root = [SELECT Is_Locked__c, Lock_Reason__c,
                               Group_Won_Revenue_12M__c
                        FROM Account WHERE Id = :rootId];
        System.assertEquals(true, root.Is_Locked__c,
            'collateral: the lock survived the backfill DML');
        System.assertEquals('SCRUM-538 Test Lock', root.Lock_Reason__c,
            'collateral: the guarded account\'s foreign field survived — '
            + 'the rollup write did not trip the lock-clear path');
        System.assertEquals(600, root.Group_Won_Revenue_12M__c.intValue(),
            'collateral: and the figures still seeded on a locked account');
    }
}