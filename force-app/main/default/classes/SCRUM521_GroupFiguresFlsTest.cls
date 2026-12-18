/**
 * [SCRUM-521] SCRUM521_GroupFiguresFlsTest — FLS positive + negative proof
 * for the group-figure fields, the percent-of-threshold field and the
 * threshold config object (design technical ACs 7 and 11 — the negative
 * access test against a restricted user that AC #9 of the ticket demands).
 *
 * House pattern SCRUM516LeadScoreFlsTest (newest) 1:1:
 *   - a temp User on the "Standard User" profile, PS assigned INSIDE the
 *     test (setup DML first, system context);
 *   - the negatives are asserted ONLY via getDescribe().isAccessible() /
 *     isUpdateable() READ inside System.runAs and asserted OUTSIDE any
 *     try — NO try/catch-SELECT or DML-write probes (house lesson
 *     430/470/515: a plain SOQL in runAs does not enforce field FLS and
 *     Apex DML bypasses an edit=false on a readable field, SCRUM-436);
 *   - PRECONDITION first: the Standard User has object-level ACCOUNT
 *     access, else every field negative below would be green for the WRONG
 *     reason (missing Account CRUD, not missing FLS). House SCRUM472/515.
 *
 * Grants under test (from the deployed PS metadata):
 *   SCRUM521_GroupFigures_Read : the 6 figure fields + Is_Group_Root__c
 *                                readable=true editable=false; NO entry
 *                                for Percent_of_Threshold__c.
 *                                SCRUM-538: Group_Won/Group_Pipeline REMOVED
 *                                (revenue -> Insights-only, PO 24738);
 *                                Group_Open_Cases/Size/Level ADDED.
 *   SCRUM521_GroupInsights_Read: Percent_of_Threshold__c readable=true
 *                                editable=false + the base fields.
 *                                SCRUM-538: + Group_Revenue_Rank__c and
 *                                Subtree_Won/Subtree_Open_Pipeline.
 *   SCRUM538_Group_Correction_Log (new): GRK object Read, no edit —
 *                                asserted in SCRUM538_NightlyCorrectionTest.
 *   SCRUM521_Threshold_Admin   : Threshold_Won_Revenue__c readable+
 *                                editable, object CRUD (no delete).
 *
 * The UI-level refusal is the Tester's Playwright job (house 515).
 *
 * @author developer-agent
 * @date 2026-12-10
 */
@IsTest
private class SCRUM521_GroupFiguresFlsTest {

    private static Profile stdUser;

    private static void baseSetup() {
        // SOQL only — no DML here (MIXED_DML house rule).
        stdUser = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                   LIMIT 1];
    }

    private static User mkUser(String n) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdUser.Id,
            LastName = 'SCRUM-521 ' + n,
            Alias = ('s521f' + n).left(8),
            Email = 'scr521f_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr521f_' + n + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u; // setup DML — first, system context
        return u;
    }

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName
                + ' is deployed in Test-Org (phase 3 of the deploy)');
        return found[0].Id;
    }

    private static void assign(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId, PermissionSetId = psId); // setup DML
    }

    // describe helpers: read INSIDE runAs, assert OUTSIDE the try ---------
    private static Boolean accountObjAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Account.SObjectType.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean fieldAccessible(Schema.sObjectField f, User u) {
        Boolean r = false;
        System.runAs(u) { r = f.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean fieldUpdateable(Schema.sObjectField f, User u) {
        Boolean r = false;
        System.runAs(u) { r = f.getDescribe().isUpdateable(); }
        return r;
    }

    // ----------------------------------------------------------------------
    // PRECONDITION: the Standard User reads the ACCOUNT object. Without it
    // every field negative below would be green for the wrong reason.
    // ----------------------------------------------------------------------
    @isTest
    static void precondition_standardUser_readsAccountObject() {
        baseSetup();
        User u = mkUser('pre');
        System.assert(
            accountObjAccessibleBy(u),
            'Precondition: the Standard User has no object-level Account '
                + 'access — the FLS negatives below would then test missing '
                + 'CRUD, not missing FLS.');
    }

    // ----------------------------------------------------------------------
    // AC11 NEGATIVE (base): no PS at all -> the group figures are invisible
    // and unwritable.
    // ----------------------------------------------------------------------
    @isTest
    static void noPs_groupFigures_invisible_and_unwritable() {
        baseSetup();
        User u = mkUser('nops');
        System.assert(accountObjAccessibleBy(u),
            'Precondition: Standard User must read Account, else the wall '
                + 'below is missing CRUD, not FLS.');
        System.assertEquals(false,
            fieldAccessible(Account.Own_Won_Revenue_12M__c, u),
            'AC11: without any PS the own won figure must NOT be readable.');
        System.assertEquals(false,
            fieldAccessible(Account.Group_Won_Revenue_12M__c, u),
            'AC11: without any PS the group won figure must NOT be readable.');
        System.assertEquals(false,
            fieldAccessible(Account.Percent_of_Threshold__c, u),
            'AC11: without any PS the percent figure must NOT be readable.');
        System.assertEquals(false,
            fieldUpdateable(Account.Is_Key_Account_Group__c, u),
            'AC11: without any PS the marking must NOT be writable.');
        System.assertEquals(false,
            fieldAccessible(Account.Group_Open_Cases__c, u),
            'SCRUM-538: without any PS the open-case count must NOT be '
            + 'readable (membership figures are PS-gated too).');
    }

    // ----------------------------------------------------------------------
    // AC7/AC8 positive + negative: the Read PS grants the figure fields
    // READABLE but editable=false (the system writes async), and the
    // percent figure stays INVISIBLE for the rep (AC7/AC11).
    // SCRUM-538: revenue/pipeline MOVED OUT of the Read PS into the
    // Insights PS (PO matrix 24738: Service sees membership + case count,
    // NOT revenue) — the Group_Won negative below is the 538 flip.
    // ----------------------------------------------------------------------
    @isTest
    static void readPs_figuresReadableNotEditable_percentInvisible() {
        baseSetup();
        User u = mkUser('read');
        assign(lookupPs('SCRUM521_GroupFigures_Read'), u.Id); // setup first
        System.assert(accountObjAccessibleBy(u),
            'Precondition: the Read-PS user must read Account.');
        System.assertEquals(true,
            fieldAccessible(Account.Own_Won_Revenue_12M__c, u),
            'AC7: with the Read PS the own won figure IS readable.');
        System.assertEquals(false,
            fieldAccessible(Account.Group_Won_Revenue_12M__c, u),
            'SCRUM-538 FLIP: the group revenue figure is NOT in the Read '
            + 'PS anymore — revenue/pipeline are Insights-only (PO matrix '
            + '24738: Service sees membership + cases, not revenue).');
        System.assertEquals(true,
            fieldAccessible(Account.Group_Open_Cases__c, u),
            'SCRUM-538: the open-case count IS readable (Service figure).');
        System.assertEquals(true,
            fieldAccessible(Account.Group_Size__c, u),
            'SCRUM-538: the group size IS readable (membership figure).');
        System.assertEquals(true,
            fieldAccessible(Account.Group_Level__c, u),
            'SCRUM-538: the group level IS readable (membership figure).');
        System.assertEquals(true,
            fieldAccessible(Account.Descendant_Count__c, u),
            'AC7: the descendant count IS readable.');
        System.assertEquals(true,
            fieldAccessible(Account.Is_Key_Account_Group__c, u),
            'AC7: the key-account-group marking IS readable.');
        System.assertEquals(true,
            fieldAccessible(Account.Is_Group_Root__c, u),
            'AC7: the group-root formula IS readable (report filter).');
        System.assertEquals(false,
            fieldUpdateable(Account.Own_Won_Revenue_12M__c, u),
            'AC8: the figures must NOT be editable by hand.');
        System.assertEquals(false,
            fieldUpdateable(Account.Is_Key_Account_Group__c, u),
            'AC8: the marking must NOT be editable by hand.');
        System.assertEquals(false,
            fieldAccessible(Account.Percent_of_Threshold__c, u),
            'AC7/AC11 NEGATIVE: a rep with the Read PS must NOT see the '
                + 'percent-of-threshold figure.');
    }

    // ----------------------------------------------------------------------
    // AC7 positive: the Insights PS (Sales Management / Sales Operations)
    // makes the percent figure readable — still not editable.
    // ----------------------------------------------------------------------
    @isTest
    static void insightsPs_percentReadable() {
        baseSetup();
        User u = mkUser('insight');
        assign(lookupPs('SCRUM521_GroupInsights_Read'), u.Id); // setup first
        System.assertEquals(true,
            fieldAccessible(Account.Percent_of_Threshold__c, u),
            'AC7 positive: Sales Mgmt/Ops see how close a group is to the '
                + 'threshold.');
        System.assertEquals(false,
            fieldUpdateable(Account.Percent_of_Threshold__c, u),
            'AC7: the percent figure is system-calculated, never editable.');
        System.assertEquals(true,
            fieldAccessible(Account.Group_Won_Revenue_12M__c, u),
            'AC7: the Insights PS also carries the base fields.');
        System.assertEquals(true,
            fieldAccessible(Account.Subtree_Won_Revenue_12M__c, u),
            'SCRUM-538: the subtree figure (521-Rev-2 semantics) is '
            + 'Insights-readable.');
        System.assertEquals(true,
            fieldAccessible(Account.Group_Revenue_Rank__c, u),
            'SCRUM-538: the top-20 rank field is Insights-readable.');
    }

    // ----------------------------------------------------------------------
    // Threshold config: a user WITHOUT the Admin PS cannot see the config
    // field at all; WITH it, Sales Ops reads and edits the threshold and
    // the write control proves the grant is real (house 516 pattern).
    // ----------------------------------------------------------------------
    @isTest
    static void thresholdAdminPs_salesOpsCanEdit() {
        baseSetup();
        User u = mkUser('ops');
        // NEGATIVE first: no PS -> the config object field is invisible.
        System.assertEquals(false,
            fieldAccessible(
                Key_Account_Threshold__c.Threshold_Won_Revenue__c, u),
            'Config negative: without the Admin PS the threshold field '
                + 'must NOT be readable.');
        // POSITIVE control: with the Admin PS the write succeeds.
        assign(lookupPs('SCRUM521_Threshold_Admin'), u.Id); // setup first
        // The config trigger's reeval batch runs in this user's test context
        // and selects Account fields — the Read PS too (measured red
        // 2026-12-10: "No such column 'Group_Won_Revenue_12M__c'").
        assign(lookupPs('SCRUM521_GroupFigures_Read'), u.Id);
        // ...and the percent field as well: Sales Ops holds the Insights PS
        // in production too (AC7); without it the batch dies on
        // "No such column 'Percent_of_Threshold__c'" (measured).
        assign(lookupPs('SCRUM521_GroupInsights_Read'), u.Id);
        System.assertEquals(true,
            fieldUpdateable(
                Key_Account_Threshold__c.Threshold_Won_Revenue__c, u),
            'Config positive: Sales Ops CAN edit the threshold.');
        Decimal written = null;
        System.runAs(u) {
            insert new Key_Account_Threshold__c(
                Threshold_Won_Revenue__c = 250000); // must not throw
            // read back INSIDE runAs: the runner profile has no access to
            // the config object (measured red 2026-12-10: "No such column")
            Key_Account_Threshold__c row =
                [SELECT Threshold_Won_Revenue__c
                 FROM Key_Account_Threshold__c LIMIT 1];
            written = row.Threshold_Won_Revenue__c;
        }
        System.assertEquals(250000, written.intValue(),
            'Config positive: Sales Ops changed the threshold without IT.');
        // The config trigger enqueued the reeval batch; no stopTest here,
        // so it does not run (this proves the WRITE permission only).
    }

    // ----------------------------------------------------------------------
    // AC 8 probe (design Rev 2 §4): under API 67 a Queueable runs in the
    // ENQUEUING user's context. A rep holding ONLY the Read-PS edits their
    // deal; the enqueued recalc job then runs in that user's context, whose
    // FLS on the rollup fields is READ-only — the writes must still land.
    // SYSTEM_MODE is what makes that true: remove it and this test goes red
    // (the job's Database.update hits the FLS wall, figures stay stale).
    // ----------------------------------------------------------------------
    @isTest
    static void systemMode_rollupWritesLand_underReadOnlyUser() {
        baseSetup();
        User u = mkUser('sysmode');
        assign(lookupPs('SCRUM521_GroupFigures_Read'), u.Id); // setup first
        Id acct;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Account a = new Account(Name = '521 SysMode Write',
                                    BillingCity = 'StW1');
            insert a;
            acct = a.Id;
            insert new Opportunity(
                Name = 'Opp SysMode Write', AccountId = a.Id,
                StageName = 'Closed Won', Amount = 2500000,
                CloseDate = Date.today().addDays(-10));
        }
        Test.startTest();
        System.runAs(u) {
            // Direct enqueuer entry — deliberately NO DML: the house
            // opportunity trigger chain (SCRUM-459 FollowupMonitoringHandler)
            // runs in USER mode and u's profile lacks FLS on
            // Followup_Required__c (measured 2026-12-10: QueryException
            // "No such column ... on entity 'Opportunity'" at
            // recalculate:115). The probe targets the JOB's running
            // context, not the trigger path — afterInsertOpps only
            // extracts AccountIds, no SOQL, no DML.
            GroupRollupEnqueuer.afterInsertOpps(new List<Opportunity>{
                new Opportunity(AccountId = acct)
            });
        }
        Test.stopTest(); // the job runs HERE, in u's context
        Account chk = [SELECT Own_Won_Revenue_12M__c,
                              Group_Won_Revenue_12M__c
                       FROM Account WHERE Id = :acct];
        System.assertEquals(2500000, chk.Own_Won_Revenue_12M__c.intValue(),
            'AC 8 probe: own won figure written while the job ran in a '
            + 'Read-FLS-only user context');
        System.assertEquals(2500000, chk.Group_Won_Revenue_12M__c.intValue(),
            'AC 8 probe: group figure written via SYSTEM_MODE under API 67 '
            + 'user mode — the regression proof for Rev 2 §4');
    }

    // ----------------------------------------------------------------------
    // Prod-validation regression (user correction, 2026-12-10): the drift
    // gate's Prod validation traces (deploy 0Afg500000HfY2LCAV, Rev-1-era
    // code) showed 93x NullPointerException in recalc and 78x tmpVar1 in
    // applyUpdates — all via GroupRollupJob.execute: the Queueable runs as
    // the ENQUEUING user (API 67 user mode) and the Prod validation runner
    // holds NO SCRUM521 permission sets. This test enqueues the job as a
    // user with ZERO SCRUM521 PSs — SYSTEM_MODE must carry the whole
    // chain (queries, config read, DML) for the figures to land.
    // ----------------------------------------------------------------------
    @isTest
    static void noPs_anyUser_jobEnqueued_figuresLandViaSystemMode() {
        baseSetup(); // caches the Standard User profile for mkUser
        User u = mkUser('nopsjob'); // NO permission set assigned at all
        Id acct;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Account a = new Account(Name = '521 NoPS Job',
                                    BillingCity = 'StW2');
            insert a;
            acct = a.Id;
            insert new Opportunity(
                Name = 'Opp NoPS Job', AccountId = a.Id,
                StageName = 'Closed Won', Amount = 7500,
                CloseDate = Date.today().addDays(-5));
        }
        Test.startTest();
        System.runAs(u) {
            // Direct enqueuer entry — no Opportunity DML: the house
            // SCRUM-459 FollowupMonitoringHandler crash for users without
            // FLS is SCRUM-525, a different bug; this test targets the
            // JOB path only.
            GroupRollupEnqueuer.afterInsertOpps(new List<Opportunity>{
                new Opportunity(AccountId = acct)
            });
        }
        Test.stopTest(); // the job runs HERE, in the no-PS user's context
        Account chk = [SELECT Own_Won_Revenue_12M__c,
                              Group_Won_Revenue_12M__c
                       FROM Account WHERE Id = :acct];
        System.assertEquals(7500, chk.Own_Won_Revenue_12M__c.intValue(),
            'Prod-validation regression: own figure landed although the '
            + 'job ran in a user with NO SCRUM521 permission set');
        System.assertEquals(7500, chk.Group_Won_Revenue_12M__c.intValue(),
            'Prod-validation regression: group figure landed via SYSTEM_MODE');
    }
}