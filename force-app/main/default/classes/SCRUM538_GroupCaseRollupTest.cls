/**
 * [SCRUM-538] SCRUM538_GroupCaseRollupTest — the case strand of the
 * group-wide view (design ADR-4 step 4, ADR-6, ADR-8): open service cases
 * roll up into Group_Open_Cases__c, IDENTICAL for every member of the
 * group ("offen" := IsClosed = false, PO confirmation 24738).
 *
 * House shape inherited from SCRUM-521/442 (all measured):
 *   - fixture DML inside runAs(admin()) — the test runner has full CRUD;
 *   - ONE Test.startTest/stopTest pair per method (a second pair throws
 *     FinalException "Testing already started");
 *   - trigger-path tests let the enqueued job run inside that window;
 *   - a Case's AccountId is set by UPDATE, not by the insert (measured
 *     2026-10-10, SCRUM442ProbeTest — house SCRUM442AccountRollupTest);
 *   - a closed Case carries Ursache__c + Customer_Satisfaction__c (the
 *     org validation rules Ursache_PflichtBeiGeschlosed /
 *     Customer_Satisfaction_PflichtBeiClosed — measured red 2026-12-10);
 *   - fixture accounts carry unique short BillingCities (the SCRUM-497
 *     duplicate guard scans city-less accounts O(n^2) — ac8 measured it);
 *   - FLS negatives ONLY via getDescribe() reads inside runAs, asserted
 *     outside any try (house 430/436/470/515).
 *
 * Org fact: the hierarchy field is ParentId, NOT ParentAccountId.
 *
 * @author developer-agent
 * @date 2026-12-18
 */
@IsTest
private class SCRUM538_GroupCaseRollupTest {

    private static Profile stdProfile;

    private static User admin() {
        return new User(Id = UserInfo.getUserId());
    }

    private static User mkReadUser(String tag) {
        if (stdProfile == null) {
            stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                          LIMIT 1];
        }
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-538 Case ' + tag,
            Alias = ('s538c' + tag).left(8),
            Email = 's538c_' + tag + '_' + stamp + '@example.invalid',
            Username = 's538c_' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML — first, system context (MIXED_DML house rule)
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name = 'SCRUM521_GroupFigures_Read'
                                  LIMIT 1];
        System.assert(!ps.isEmpty(),
            'precondition: SCRUM521_GroupFigures_Read deployed (phase 3)');
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = ps[0].Id); // setup DML
        return u;
    }

    private static Account mkAccount(String name, String city, Id parentId) {
        Account a = new Account(Name = name, BillingCity = city,
                                ParentId = parentId);
        insert a;
        return a;
    }

    /** Open case on an account — AccountId via UPDATE (442 measured). */
    private static Case mkOpenCase(Id accountId, String subject) {
        Case c = new Case(Subject = subject, Status = 'New',
                          Ursache__c = 'HowToAnfrage');
        insert c;
        update new Case(Id = c.Id, AccountId = accountId);
        return [SELECT Id, Status, AccountId FROM Case WHERE Id = :c.Id];
    }

    /** Closed case on an account (validation fields carried). */
    private static Case mkClosedCase(Id accountId, String subject) {
        Case c = new Case(Subject = subject, Status = 'Closed',
                          Ursache__c = 'TechnischerFehler',
                          Customer_Satisfaction__c = 'Score_3');
        insert c;
        update new Case(Id = c.Id, AccountId = accountId);
        return [SELECT Id, Status, AccountId FROM Case WHERE Id = :c.Id];
    }

    private static Integer openCases(Id accountId) {
        return [SELECT COUNT() FROM Case
                WHERE AccountId = :accountId AND IsClosed = false];
    }

    // ----------------------------------------------------------------------
    // ADR-4 step 4 / AC: the open-case count is GROUP-WIDE — every member
    // shows the same number, closed cases excluded (IsClosed = false).
    // ----------------------------------------------------------------------
    @isTest
    static void case_groupWideIdenticalForEveryMember() {
        Id rootId, c1Id, c2Id;
        System.runAs(admin()) {
            Account root = mkAccount('538 Case Root', 'StC0', null);
            rootId = root.Id;
            Account c1 = mkAccount('538 Case Sub1', 'StC1', rootId);
            c1Id = c1.Id;
            Account c2 = mkAccount('538 Case Sub2', 'StC2', rootId);
            c2Id = c2.Id;
            mkOpenCase(rootId, 'root open 1');
            mkOpenCase(rootId, 'root open 2');
            mkOpenCase(c1Id, 'sub1 open');
            mkClosedCase(c1Id, 'sub1 closed — must NOT count');
            mkOpenCase(c2Id, 'sub2 open');
            Test.startTest();
            GroupRollupService.recalc(
                new Set<Id>{ rootId, c1Id, c2Id });
            Test.stopTest();
        }
        Integer rootCases = [SELECT Group_Open_Cases__c FROM Account
                             WHERE Id = :rootId].Group_Open_Cases__c.intValue();
        Integer c1Cases = [SELECT Group_Open_Cases__c FROM Account
                           WHERE Id = :c1Id].Group_Open_Cases__c.intValue();
        Integer c2Cases = [SELECT Group_Open_Cases__c FROM Account
                           WHERE Id = :c2Id].Group_Open_Cases__c.intValue();
        System.assertEquals(4, rootCases,
            'AC: group open cases = 2 (root) + 1 (sub1) + 1 (sub2); the '
            + 'closed case does not count');
        System.assertEquals(4, c1Cases,
            'AC: the subsidiary shows the SAME group-wide figure');
        System.assertEquals(4, c2Cases,
            'AC: every member of the group carries the identical number');
    }

    // ----------------------------------------------------------------------
    // ADR-6 trigger path: inserting a case with an Account enqueues the
    // rollup — NO explicit service call. The job runs inside the window.
    // ----------------------------------------------------------------------
    @isTest
    static void case_triggerPath_insertEnqueuesRollup() {
        Id rootId, childId;
        System.runAs(admin()) {
            Account root = mkAccount('538 Trig Root', 'StC3', null);
            rootId = root.Id;
            Account child = mkAccount('538 Trig Child', 'StC4', rootId);
            childId = child.Id;
            Test.startTest();
            // insert WITHOUT AccountId (442 measured), then attach: the
            // attach update is the relevant event (old null -> new root)
            Case c = new Case(Subject = 'trigger path', Status = 'New',
                              Ursache__c = 'HowToAnfrage');
            insert c;
            update new Case(Id = c.Id, AccountId = childId);
            Test.stopTest(); // GroupCaseRollupTrigger -> job runs HERE
        }
        Account root = [SELECT Group_Open_Cases__c FROM Account
                        WHERE Id = :rootId];
        Account child = [SELECT Group_Open_Cases__c FROM Account
                         WHERE Id = :childId];
        System.assertEquals(1, root.Group_Open_Cases__c.intValue(),
            'ADR-6: the trigger path alone rolled the case up to the root');
        System.assertEquals(1, child.Group_Open_Cases__c.intValue(),
            'ADR-6: and to the member itself — group-wide identical');
    }

    // ----------------------------------------------------------------------
    // Lifecycle: close / reopen / delete each re-enqueue via the trigger
    // (afterUpdateCases relevance: Status change; afterDeleteCases).
    // ONE start/stop pair; the explicit recalc calls share it (ac15
    // precedent: two recalc calls in one window are house-legal).
    // ----------------------------------------------------------------------
    @isTest
    static void case_closeReopenDelete_keepFigureCorrect() {
        Id rootId;
        System.runAs(admin()) {
            Account root = mkAccount('538 Life Root', 'StC5', null);
            rootId = root.Id;
            Case c = mkOpenCase(rootId, 'lifecycle case');
            Test.startTest();
            GroupRollupService.recalc(new Set<Id>{ rootId });
            System.assertEquals(1,
                [SELECT Group_Open_Cases__c FROM Account
                 WHERE Id = :rootId].Group_Open_Cases__c.intValue(),
                'lifecycle precondition: the open case counts');
            // close: validation fields carried (Ursache + Satisfaction)
            update new Case(Id = c.Id, Status = 'Closed',
                            Ursache__c = 'TechnischerFehler',
                            Customer_Satisfaction__c = 'Score_3');
            GroupRollupService.recalc(new Set<Id>{ rootId });
            System.assertEquals(0,
                [SELECT Group_Open_Cases__c FROM Account
                 WHERE Id = :rootId].Group_Open_Cases__c.intValue(),
                'a closed case leaves the open count');
            // reopen
            update new Case(Id = c.Id, Status = 'New');
            GroupRollupService.recalc(new Set<Id>{ rootId });
            System.assertEquals(1,
                [SELECT Group_Open_Cases__c FROM Account
                 WHERE Id = :rootId].Group_Open_Cases__c.intValue(),
                'a reopened case counts again');
            // delete
            delete c;
            GroupRollupService.recalc(new Set<Id>{ rootId });
            System.assertEquals(0,
                [SELECT Group_Open_Cases__c FROM Account
                 WHERE Id = :rootId].Group_Open_Cases__c.intValue(),
                'a deleted case leaves the count');
            Test.stopTest();
        }
    }

    // ----------------------------------------------------------------------
    // A move between groups updates BOTH groups' case figures — the same
    // compensation the revenue strand proves in ac3 (521).
    // ----------------------------------------------------------------------
    @isTest
    static void case_moveBetweenGroups_updatesBoth() {
        Id rootA, rootB, childId;
        System.runAs(admin()) {
            Account a = mkAccount('538 Move A', 'StC6', null);
            rootA = a.Id;
            Account b = mkAccount('538 Move B', 'StC7', null);
            rootB = b.Id;
            Account child = mkAccount('538 Move Child', 'StC8', rootA);
            childId = child.Id;
            mkOpenCase(childId, 'moving case');
            mkOpenCase(rootB, 'B own case');
            Test.startTest();
            GroupRollupService.recalc(
                new Set<Id>{ rootA, rootB, childId });
            // the move — trigger path enqueues old + new root (521 ac3)
            update new Account(Id = childId, ParentId = rootB);
            GroupRollupService.recalc(
                new Set<Id>{ childId, rootA, rootB });
            Test.stopTest();
        }
        Account a = [SELECT Group_Open_Cases__c FROM Account
                     WHERE Id = :rootA];
        Account b = [SELECT Group_Open_Cases__c FROM Account
                     WHERE Id = :rootB];
        Account child = [SELECT Group_Open_Cases__c FROM Account
                         WHERE Id = :childId];
        System.assertEquals(0, a.Group_Open_Cases__c.intValue(),
            'the old group lost the moved case');
        System.assertEquals(2, b.Group_Open_Cases__c.intValue(),
            'the new group = own 1 + moved 1');
        System.assertEquals(2, child.Group_Open_Cases__c.intValue(),
            'the moved member shows the NEW group figure');
    }

    // ----------------------------------------------------------------------
    // Merge (521 AC 5b shape): the detail's open cases ride to the master;
    // the account-merge compensation re-enqueues the master, whose recalc
    // recounts the group — no trigger fires on the reparented cases.
    // ----------------------------------------------------------------------
    @isTest
    static void case_mergeDetail_compensationCountsMergedCases() {
        Id masterId, detailId;
        System.runAs(admin()) {
            Account m = mkAccount('538 Merge Master', 'StC9', null);
            masterId = m.Id;
            Account d = mkAccount('538 Merge Detail', 'StG5', null);
            detailId = d.Id;
            mkOpenCase(masterId, 'master case');
            mkOpenCase(detailId, 'detail case');
            GroupRollupService.recalc(
                new Set<Id>{ masterId, detailId });
            System.assertEquals(1,
                [SELECT Group_Open_Cases__c FROM Account
                 WHERE Id = :masterId].Group_Open_Cases__c.intValue(),
                'precondition: master group counts its own case');
            Test.startTest();
            Database.merge(new Account(Id = masterId),
                           new Account(Id = detailId));
            Test.stopTest(); // the compensation job runs HERE (521 ac9)
        }
        Account m = [SELECT Group_Open_Cases__c, Group_Size__c
                     FROM Account WHERE Id = :masterId];
        System.assertEquals(2, m.Group_Open_Cases__c.intValue(),
            'merge compensation: master group = master 1 + merged detail 1');
        System.assertEquals(1, m.Group_Size__c.intValue(),
            'the merged detail left the group — size 1');
    }

    // ----------------------------------------------------------------------
    // Bulk shape (house ac8 scale): 50 accounts, 98 cases in ONE bulk
    // statement each (house bulk memory: separate inserts = separate
    // trigger invocations). The test passing IS the governor-limit proof.
    // ----------------------------------------------------------------------
    @isTest
    static void case_bulk50Accounts98Cases() {
        Id rootId;
        System.runAs(admin()) {
            Account root = mkAccount('538 Bulk Root', 'StB50', null);
            rootId = root.Id;
            List<Account> kids = new List<Account>();
            for (Integer i = 0; i < 49; i++) {
                kids.add(new Account(Name = '538 Bulk Kid ' + i,
                                     BillingCity = 'StK' + i,
                                     ParentId = rootId));
            }
            insert kids; // ONE bulk statement
            List<Case> cases = new List<Case>();
            for (Integer i = 0; i < 98; i++) {
                cases.add(new Case(Subject = 'bulk ' + i, Status = 'New',
                                   Ursache__c = 'HowToAnfrage'));
            }
            insert cases; // ONE bulk statement — no AccountId yet (442)
            List<Case> attach = new List<Case>();
            for (Integer i = 0; i < cases.size(); i++) {
                attach.add(new Case(Id = cases[i].Id,
                                    AccountId = (Math.mod(i, 2) == 0)
                                        ? rootId : kids[Math.mod(i, 49)].Id));
            }
            Test.startTest();
            update attach; // ONE bulk statement — the trigger fires once
            Test.stopTest(); // the enqueued job runs HERE
        }
        Account root = [SELECT Group_Open_Cases__c FROM Account
                        WHERE Id = :rootId];
        System.assertEquals(98, root.Group_Open_Cases__c.intValue(),
            'bulk: the group-wide figure counts all 98 open cases across '
            + '50 members — one job, chunked, within limits');
    }

    // ----------------------------------------------------------------------
    // PO CRUD matrix (comment 24736/24738): SERVICE staff see the case
    // count and the membership figures, NOT the revenue. Negative via
    // describe INSIDE runAs, asserted OUTSIDE (house 430/436/470/515).
    // ----------------------------------------------------------------------
    @isTest
    static void serviceUser_seesCaseCount_notRevenue() {
        User u = mkReadUser('svc');
        Boolean caseCountReadable = false;
        Boolean wonReadable = false;
        Boolean sizeReadable = false;
        System.runAs(u) {
            caseCountReadable =
                Account.Group_Open_Cases__c.getDescribe().isAccessible();
            wonReadable =
                Account.Group_Won_Revenue_12M__c.getDescribe().isAccessible();
            sizeReadable =
                Account.Group_Size__c.getDescribe().isAccessible();
        }
        System.assertEquals(true, caseCountReadable,
            'Service: the open-case count IS readable (Figures PS)');
        System.assertEquals(true, sizeReadable,
            'Service: the group size IS readable (Figures PS)');
        System.assertEquals(false, wonReadable,
            'Service NEGATIVE: revenue/pipeline figures stay invisible '
            + '(Insights PS only — PO matrix 24738)');
    }
}