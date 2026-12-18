/**
 * [SCRUM-521] GroupRollupTriggerTest — trigger-level proofs (design
 * technical ACs 1, 3-enqueue, 5, plus the config trigger's single-record
 * convention).
 *
 * House shape as in GroupRollupServiceTest: temp user + Read-PS assigned
 * inside the test (setup DML first), fixture DML in a runAs(admin())
 * savepoint, business DML under runAs, ONE start/stop pair per method,
 * DmlException messages captured in the catch and asserted OUTSIDE the
 * try (house FLS-test lesson: asserts belong outside).
 *
 * The hierarchy field is ParentId in this org (NOT ParentAccountId —
 * verified by describe + SOQL, 2026-12-10).
 *
 * @author developer-agent
 * @date 2026-12-10
 */
@IsTest
private class GroupRollupTriggerTest {

    private static Profile stdProfile;
    private static User readUser;
    private static User opsUser;

    private static User userWithReadPs() {
        if (readUser != null) {
            return readUser;
        }
        if (stdProfile == null) {
            stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                          LIMIT 1];
        }
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-521 Trigger',
            Alias = 's521trig',
            Email = 's521trig_' + stamp + '@example.invalid',
            Username = 's521trig_' + stamp + '@example.invalid',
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
        readUser = u;
        return u;
    }

    private static User userWithThresholdAdminPs() {
        if (opsUser != null) {
            return opsUser;
        }
        if (stdProfile == null) {
            stdProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                          LIMIT 1];
        }
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdProfile.Id,
            LastName = 'SCRUM-521 Ops',
            Alias = 's521ops',
            Email = 's521ops_' + stamp + '@example.invalid',
            Username = 's521ops_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML — first, system context (MIXED_DML house rule)
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name IN
                                  ('SCRUM521_Threshold_Admin',
                                   'SCRUM521_GroupFigures_Read',
                                   'SCRUM521_GroupInsights_Read')];
        System.assertEquals(3, ps.size(),
            'precondition: all three SCRUM-521 PSs deployed (phase 3)');
        for (PermissionSet p : ps) {
            insert new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = p.Id); // setup DML
        }
        // ALL THREE PSs: the ASYNC reeval batch the config trigger enqueues
        // runs in the acting user's context in tests, and its QueryLocator
        // selects the figure fields AND the percent field (measured red
        // 2026-12-10: "No such column 'Percent_of_Threshold__c'" without
        // Insights). Sales Ops holds all three in production too (AC7).
        opsUser = u;
        return u;
    }

    private static User admin() {
        return new User(Id = UserInfo.getUserId());
    }

    // DmlException.getMessage() wraps the addError into
    // "Update failed. First exception on row 0 with id ...; first error:
    // <TYPE>, <addError text>" (measured: ac1b total 264 chars for a
    // ~150-char addError). The 255-char house limit binds the ADDERROR,
    // not the platform wrapper — so the length asserts cut down to the
    // addError part.
    private static String addErrorPart(String msg) {
        String m = msg;
        Integer i = m.indexOf('first error: ');
        if (i >= 0) {
            m = m.substring(i + 'first error: '.length());
            Integer comma = m.indexOf(', ');
            if (comma >= 0) {
                m = m.substring(comma + 2);
            }
        }
        return m.endsWith(': []') ? m.left(m.length() - 4) : m;
    }

    // ----------------------------------------------------------------------
    // AC1a: direct self-parent is rejected with the clear German message.
    // ----------------------------------------------------------------------
    @isTest
    static void ac1a_directSelfParent_rejected() {
        User u = userWithReadPs();
        Id acct;
        System.runAs(admin()) {
            Account a = new Account(Name = '521 Self Parent');
            insert a;
            acct = a.Id;
            String msg = null;
            System.runAs(admin()) {
                try {
                    update new Account(Id = acct, ParentId = acct);
                } catch (DmlException e) {
                    msg = e.getMessage();
                }
            }
            System.assert(msg != null,
                'AC1a: a self-parent update MUST be rejected');
            // 538 review blocker 1: the assert set must FAIL against the
            // OLD short message — so it pins the full 538 ADR-5 shape:
            // prefix, chain form, the company named (twice: A -> A), 255 cap.
            System.assert(msg.contains('Zyklus in der Firmenhierarchie'),
                'AC1a: the 538 ADR-5 prefix is missing, got: ' + msg);
            System.assert(msg.contains('521 Self Parent → 521 Self Parent'),
                'AC1a: the chain must name the company (self-parent closes '
                + 'A → A), got: ' + msg);
            System.assert(msg.contains('eigene Vorfahr sein'),
                'AC1a: the rejection must explain the rule, got: ' + msg);
            System.assert(addErrorPart(msg).length() <= 255,
                'AC1a: the addError must stay within the 255-char house '
                + 'limit, got ' + addErrorPart(msg).length() + ': ' + msg);
        }
    }

    // ----------------------------------------------------------------------
    // AC1b: an indirect 3-level cycle (A -> C closes A->C->B->A) is
    // rejected with the same clear message.
    // ----------------------------------------------------------------------
    @isTest
    static void ac1b_threeLevelCycle_rejected() {
        User u = userWithReadPs();
        Id aId;
        System.runAs(admin()) {
            Account a = new Account(Name = '521 Cycle A');
            insert a;
            aId = a.Id;
            Account b = new Account(Name = '521 Cycle B', ParentId = aId);
            insert b;
            Account c = new Account(Name = '521 Cycle C', ParentId = b.Id);
            insert c;
            String msg = null;
            System.runAs(admin()) {
                try {
                    // A's new parent becomes C: A -> C -> B -> A
                    update new Account(Id = aId, ParentId = c.Id);
                } catch (DmlException e) {
                    msg = e.getMessage();
                }
            }
            System.assert(msg != null,
                'AC1b: a multi-level cycle MUST be rejected');
            // 538 review blocker 1: chain + every involved company named.
            // The walk order is A -> C -> B -> A (A's NEW parent is C, C's
            // parent B, B's parent A): all three names AND the loop-closing
            // repeat must be pinned, or the assert would also pass with the
            // old short message.
            System.assert(msg.contains('Zyklus in der Firmenhierarchie'),
                'AC1b: the 538 ADR-5 prefix is missing, got: ' + msg);
            System.assert(msg.contains('521 Cycle A → 521 Cycle C '
                                       + '→ 521 Cycle B '
                                       + '→ 521 Cycle A'),
                'AC1b: the chain must name every involved company in walk '
                + 'order (A → C → B → A), got: ' + msg);
            System.assert(msg.contains('(521 Cycle A)'),
                'AC1b: the suffix must name the offending company, got: '
                + msg);
            System.assert(addErrorPart(msg).length() <= 255,
                'AC1b: the addError must stay within the 255-char house '
                + 'limit, got ' + addErrorPart(msg).length() + ': ' + msg);
        }
    }

    // Prod-Org drift gate (run 50302360261, validation 0Afg500000Hu6YnCAJ):
    // the active Prod fuzzy duplicate rule (Test-Org has none) blocked the
    // first ring insert of ac1b2 — "DUPLICATES_DETECTED, first exception on
    // row 0" although every name is unique. House pattern since
    // SCRUM-497/523/526: fixture DML carries Database.DMLOptions with
    // DuplicateRuleHeader.allowSave = true.
    private static Database.DMLOptions allowSaveOptions() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    // ----------------------------------------------------------------------
    // AC1b-2 (538 review blocker 1): the 255-character TRUNCATION is
    // protected too. A 10-company cycle with 20-char names overflows the
    // full chain (12*20+111 = 351 > 255): buildCycleMessage keeps the LAST
    // names with a leading '…' inside the budget, so the HEAD names
    // must be GONE from the message while the offending company (named in
    // the suffix) stays — an assert that would pass with any untruncated
    // or left(255)-hard-cut variant is not enough, the dropped head names
    // are the proof.
    // ----------------------------------------------------------------------
    @isTest
    static void ac1b2_cycleMessage_truncatesAt255KeepingTail() {
        User u = userWithReadPs();
        String[] names = new String[]{};
        Id n1;
        System.runAs(admin()) {
            Id prev = null;
            for (Integer i = 1; i <= 10; i++) {
                // exactly 20 chars for the truncation arithmetic — Apex
                // String has NO padLeft (measured red in deploy
                // 0AfWU00000e2oZZ0AY), so zero-pad via ('00000'+s).right(5)
                String nm = '538 Trunc Firm '
                    + ('00000' + String.valueOf(i)).right(5);
                System.assertEquals(20, nm.length(),
                    'fixture: the truncation arithmetic needs 20-char names');
                names.add(nm);
                Account a = new Account(Name = nm, ParentId = prev,
                                        BillingCity = 'Trunc' + i);
                Database.insert(a, allowSaveOptions());
                if (i == 1) {
                    n1 = a.Id;
                }
                prev = a.Id;
            }
            String msg = null;
            System.runAs(admin()) {
                try {
                    // closes the 10-ring: N1 -> N10 -> N9 -> ... -> N2 -> N1.
                    // BARE update on purpose: measured 2026-12-18 (probe
                    // runs in Test-Org), Database.update with ANY DMLOptions
                    // — even empty ones — does NOT throw on the cycle
                    // guard's addError (record stays unsaved, no exception),
                    // so the assertions below would never see the message.
                    // Prod-side safety of the bare statement: the drift-gate
                    // run 50302360261 shows ac1a/ac1b/ac1c passing in Prod
                    // with bare account updates — the fuzzy rule blocks the
                    // INSERT path (fixed above with allowSave), not these.
                    update new Account(Id = n1, ParentId = prev);
                } catch (DmlException e) {
                    msg = e.getMessage();
                }
            }
            System.assert(msg != null,
                'AC1b-2: a 10-level cycle MUST be rejected');
            System.assert(addErrorPart(msg).length() <= 255,
                'AC1b-2: the truncation keeps the message <= 255, got '
                + addErrorPart(msg).length() + ': ' + msg);
            System.assert(msg.contains('…'),
                'AC1b-2: a chain that does not fit must keep the tail with '
                + 'a leading ellipsis, got: ' + msg);
            System.assert(msg.contains(names[0]),
                'AC1b-2: the offending company stays (suffix names it), '
                + 'got: ' + msg);
            // the HEAD of the walk (N10, N9) must be cut — the tail-keep
            // budget fits 6 of 11 chain entries, so the first five are gone.
            System.assert(!msg.contains(names[9]),
                'AC1b-2: the truncated head must NOT appear anymore, got: '
                + msg);
            System.assert(!msg.contains(names[8]),
                'AC1b-2: the truncated head must NOT appear anymore, got: '
                + msg);
            System.assert(msg.contains('→'),
                'AC1b-2: the kept tail is still a chain, got: ' + msg);
        }
    }

    // ----------------------------------------------------------------------
    // AC1c positive counter-proof: legitimate reparenting succeeds and
    // the guard does not block unrelated saves.
    // ----------------------------------------------------------------------
    @isTest
    static void ac1c_legitimateReparent_succeeds() {
        User u = userWithReadPs();
        Id r1, r2, x;
        System.runAs(admin()) {
            Account a1 = new Account(Name = '521 Legit R1');
            insert a1;
            r1 = a1.Id;
            Account a2 = new Account(Name = '521 Legit R2');
            insert a2;
            r2 = a2.Id;
            Account child = new Account(Name = '521 Legit Child',
                                        ParentId = r1);
            insert child;
            x = child.Id;
            System.runAs(admin()) {
                update new Account(Id = x, ParentId = r2); // must not throw
            }
        }
        Account after = [SELECT ParentId FROM Account WHERE Id = :x];
        System.assertEquals(r2, after.ParentId,
            'AC1c: a legitimate move succeeds');
    }

    // ----------------------------------------------------------------------
    // AC3 (enqueue half): the move enqueues for OLD and NEW root — proven
    // by the RESULT after the trigger path ran: both groups updated
    // without any explicit service call.
    // ----------------------------------------------------------------------
    @isTest
    static void ac3_moveEnqueuesOldAndNewRoot() {
        User u = userWithReadPs();
        Id rootA, rootB, child;
        System.runAs(admin()) {
            Account a = new Account(Name = '521 Enq A');
            insert a;
            rootA = a.Id;
            Account b = new Account(Name = '521 Enq B');
            insert b;
            rootB = b.Id;
            Account c = new Account(Name = '521 Enq Child', ParentId = rootA);
            insert c;
            child = c.Id;
            insert new List<Opportunity>{
                new Opportunity(Name = 'Enq A won', AccountId = rootA,
                                StageName = 'Closed Won', Amount = 100,
                                CloseDate = Date.today().addDays(-10)),
                new Opportunity(Name = 'Enq child won', AccountId = child,
                                StageName = 'Closed Won', Amount = 400,
                                CloseDate = Date.today().addDays(-20)),
                new Opportunity(Name = 'Enq B won', AccountId = rootB,
                                StageName = 'Closed Won', Amount = 50,
                                CloseDate = Date.today().addDays(-30))
            };
            System.runAs(admin()) {
                Test.startTest();
                GroupRollupService.recalc(
                    new Set<Id>{ rootA, rootB, child }); // initial state
                // the move — ONLY the trigger path, no explicit recalc
                update new Account(Id = child, ParentId = rootB);
                Test.stopTest(); // the enqueued job (old + new root) runs
            }
        }
        Account a = [SELECT Group_Won_Revenue_12M__c, Descendant_Count__c
                     FROM Account WHERE Id = :rootA];
        Account b = [SELECT Group_Won_Revenue_12M__c, Descendant_Count__c
                     FROM Account WHERE Id = :rootB];
        System.assertEquals(100, a.Group_Won_Revenue_12M__c.intValue(),
            'AC3: old root updated via the trigger path');
        System.assertEquals(0, a.Descendant_Count__c.intValue(),
            'AC3: old root lost its descendant');
        System.assertEquals(450, b.Group_Won_Revenue_12M__c.intValue(),
            'AC3: new root updated via the trigger path');
        System.assertEquals(1, b.Descendant_Count__c.intValue(),
            'AC3: new root gained the descendant');
    }

    // ----------------------------------------------------------------------
    // AC5 (trigger half): deleting a child updates the ancestors.
    // ----------------------------------------------------------------------
    @isTest
    static void ac5_accountDeleteUpdatesAncestors() {
        User u = userWithReadPs();
        Id root, child;
        System.runAs(admin()) {
            Account r = new Account(Name = '521 Del Root');
            insert r;
            root = r.Id;
            Account c = new Account(Name = '521 Del Child', ParentId = root);
            insert c;
            child = c.Id;
            insert new List<Opportunity>{
                new Opportunity(Name = 'Del root won', AccountId = root,
                                StageName = 'Closed Won', Amount = 100,
                                CloseDate = Date.today().addDays(-10)),
                new Opportunity(Name = 'Del child open', AccountId = child,
                                StageName = 'Prospecting', Amount = 200,
                                CloseDate = Date.today().addDays(-10))
                // OPEN deal: the house blocks deleting an account with
                // closed-won opportunities (measured red 2026-12-10)
            };
            System.runAs(admin()) {
                Test.startTest();
                GroupRollupService.recalc(new Set<Id>{ root, child });
                delete [SELECT Id FROM Account WHERE Id = :child];
                Test.stopTest(); // the delete-enqueued job runs
            }
        }
        Account r = [SELECT Group_Won_Revenue_12M__c, Descendant_Count__c
                     FROM Account WHERE Id = :root];
        System.assertEquals(100, r.Group_Won_Revenue_12M__c.intValue(),
            'AC5: ancestor updated via the delete path');
        System.assertEquals(0, r.Descendant_Count__c.intValue(),
            'AC5: descendant count dropped via the delete path');
    }

    // ----------------------------------------------------------------------
    // AC4 (opportunity trigger half): a new won deal updates the account
    // figures through the Opportunity trigger alone.
    // ----------------------------------------------------------------------
    @isTest
    static void ac4_wonOppInsert_updatesFigures() {
        User u = userWithReadPs();
        Id acct;
        System.runAs(admin()) {
            Account a = new Account(Name = '521 Opp Trig');
            insert a;
            acct = a.Id;
            System.runAs(admin()) {
                Test.startTest();
                insert new Opportunity(
                    Name = '521 won via trigger', AccountId = acct,
                    StageName = 'Closed Won', Amount = 500,
                    CloseDate = Date.today().addDays(-5));
                Test.stopTest();
            }
        }
        Account after = [SELECT Own_Won_Revenue_12M__c,
                                Group_Won_Revenue_12M__c
                         FROM Account WHERE Id = :acct];
        System.assertEquals(500, after.Own_Won_Revenue_12M__c.intValue(),
            'AC4: opportunity trigger enqueued the recalc');
        System.assertEquals(500, after.Group_Won_Revenue_12M__c.intValue(),
            'AC4: group figure too');
    }

    // ----------------------------------------------------------------------
    // Config trigger: the single-record convention — a second row is
    // rejected, and a multi-row first insert is rejected outright.
    // ----------------------------------------------------------------------
    @isTest
    static void configTrigger_secondRow_rejected() {
        User ops = userWithThresholdAdminPs();
        System.runAs(ops) {
            insert new Key_Account_Threshold__c(
                Threshold_Won_Revenue__c = 100);
            String msg = null;
            try {
                insert new Key_Account_Threshold__c(
                    Threshold_Won_Revenue__c = 200);
            } catch (DmlException e) {
                msg = e.getMessage();
            }
            System.assert(msg != null,
                'Config: a second threshold row MUST be rejected');
            System.assert(msg.contains('Schwellenwert'),
                'Config: clear German message expected, got: ' + msg);
        }
    }

    @isTest
    static void configTrigger_multiRowInsert_rejected() {
        User ops = userWithThresholdAdminPs();
        System.runAs(ops) {
            String msg = null;
            try {
                insert new List<Key_Account_Threshold__c>{
                    new Key_Account_Threshold__c(
                        Threshold_Won_Revenue__c = 100),
                    new Key_Account_Threshold__c(
                        Threshold_Won_Revenue__c = 200)
                };
            } catch (DmlException e) {
                msg = e.getMessage();
            }
            System.assert(msg != null,
                'Config: a multi-row insert MUST be rejected');
            System.assert(msg.contains('Schwellenwert'),
                'Config: clear German message expected, got: ' + msg);
        }
    }

    // ----------------------------------------------------------------------
    // Review-Fix 2026-12-10 (architect-agent, REQUEST_CHANGES): die drei
    // Pfade unten schliessen die Coverage-Luecke im Enqueuer (CI-Messung
    // 66 %): Account-Undelete, hasFired-Guard bei doppeltem Parent-Wechsel
    // in EINER Transaktion, Deal-Wechsel zwischen zwei Accounts.
    // ----------------------------------------------------------------------

    @isTest
    static void enqueuer_accountUndelete_enqueuesOldParent() {
        Id parent;
        System.runAs(admin()) {
            Account p = new Account(Name = '521 UnDel Parent');
            insert p;
            parent = p.Id;
            Account c = new Account(Name = '521 UnDel Child',
                                    ParentId = parent);
            insert c;
            // OPEN deal on the child — the house blocks deleting an account
            // that carries closed-won deals (measured, SCRUM-521 run 1).
            insert new Opportunity(Name = 'Opp open child',
                                   AccountId = c.Id,
                                   StageName = 'Prospecting',
                                   Amount = 500,
                                   CloseDate = Date.today().addDays(-5));
            Database.delete(new List<Account>{ c });
            Test.startTest();
            // after-delete already enqueued the parent; the undelete
            // enqueues it AGAIN — afterUndeleteAccounts must run.
            Database.undelete(new List<SObject>{ c });
            Test.stopTest();
        }
        Account p = [SELECT Group_Won_Revenue_12M__c, Group_Open_Pipeline__c
                     FROM Account WHERE Id = :parent];
        System.assertEquals(0, (p.Group_Won_Revenue_12M__c == null
                                ? 0 : p.Group_Won_Revenue_12M__c).intValue(),
            'UnDelete: no closed-won deals in this group');
        System.assertEquals(500, p.Group_Open_Pipeline__c.intValue(),
            'UnDelete: restored child open deal counts in the parent group');
    }

    @isTest
    static void enqueuer_twoParentChangesOneTransaction_guardFires() {
        Id rootA, rootB, rootC, child;
        System.runAs(admin()) {
            Account ra = new Account(Name = '521 Twice A');
            insert ra;
            rootA = ra.Id;
            Account rb = new Account(Name = '521 Twice B');
            insert rb;
            rootB = rb.Id;
            Account rc = new Account(Name = '521 Twice C');
            insert rc;
            rootC = rc.Id;
            Account c = new Account(Name = '521 Twice Child',
                                    ParentId = rootA);
            insert c;
            child = c.Id;
            insert new Opportunity(Name = 'Opp won twice',
                                   AccountId = c.Id,
                                   StageName = 'Closed Won',
                                   Amount = 400,
                                   CloseDate = Date.today().addDays(-5));
            // TWO moves in ONE transaction: the first after-update enqueues
            // and sets the static hasFired guard; the second invocation must
            // return early. The figures still end up correct because the
            // enqueued job recomputes from the DB state at stopTest, which
            // already carries the SECOND parent.
            update new Account(Id = child, ParentId = rootB);
            update new Account(Id = child, ParentId = rootC);
            Test.startTest();
            Test.stopTest();
        }
        Account a = [SELECT Group_Won_Revenue_12M__c
                     FROM Account WHERE Id = :rootA];
        Account cAcct = [SELECT Group_Won_Revenue_12M__c
                         FROM Account WHERE Id = :rootC];
        System.assertEquals(400, cAcct.Group_Won_Revenue_12M__c.intValue(),
            'Guard: final parent carries the deal (job saw the DB state)');
        System.assertEquals(0, (a.Group_Won_Revenue_12M__c == null
                                ? 0 : a.Group_Won_Revenue_12M__c).intValue(),
            'Guard: original parent lost the deal');
    }

    @isTest
    static void enqueuer_dealMoveBetweenAccounts_bothGroupsRecompute() {
        Id acctA, acctB;
        Opportunity deal;
        System.runAs(admin()) {
            Account a = new Account(Name = '521 Move A');
            insert a;
            acctA = a.Id;
            Account b = new Account(Name = '521 Move B');
            insert b;
            acctB = b.Id;
            deal = new Opportunity(Name = 'Opp moving',
                                   AccountId = acctA,
                                   StageName = 'Closed Won',
                                   Amount = 700,
                                   CloseDate = Date.today().addDays(-5));
            insert deal;
            Test.startTest();
            // after-update on the deal enqueues OLD and NEW account — the
            // AccountId-change branch of afterUpdateOpps.
            deal.AccountId = acctB;
            update deal;
            Test.stopTest();
        }
        Account a = [SELECT Group_Won_Revenue_12M__c
                     FROM Account WHERE Id = :acctA];
        Account b = [SELECT Group_Won_Revenue_12M__c
                     FROM Account WHERE Id = :acctB];
        System.assertEquals(0, (a.Group_Won_Revenue_12M__c == null
                                ? 0 : a.Group_Won_Revenue_12M__c).intValue(),
            'Deal move: old account lost the deal');
        System.assertEquals(700, b.Group_Won_Revenue_12M__c.intValue(),
            'Deal move: new account carries the deal');
    }
}