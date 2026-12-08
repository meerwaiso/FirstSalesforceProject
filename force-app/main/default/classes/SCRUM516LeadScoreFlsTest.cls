/**
 * [SCRUM-516] FLS positive + negative proof for the two new Lead fields and
 * the config object — AC7 (config read-only for reps), AC8 (nobody edits the
 * score by hand), T1/AC6 (without the PS the score is invisible).
 *
 * House pattern SCRUM515PreferredContactLanguageFlsTest (newest) +
 * SCRUM472CompanySizeFlsTest (SAME object — Lead):
 *   - a temp User on the "Standard User" profile, PS assigned INSIDE the test;
 *   - the negatives are asserted ONLY via getDescribe().isAccessible() /
 *     isUpdateable() READ inside System.runAs and asserted OUTSIDE any try.
 *     NO try/catch-SELECT or DML-write probes: house lesson 430/470/515 —
 *     they cannot fail reliably, because Apex DML bypasses an edit=false on a
 *     field the user may READ (SCRUM-436), and a plain SOQL in runAs does not
 *     enforce field FLS. The UI-level refusal is the Tester's Playwright job.
 *   - PRECONDITION first: the Standard User has object-level Lead access, else
 *     every field assert below would be green for the WRONG reason (missing
 *     Lead CRUD, not missing FLS). House SCRUM472/515.
 *
 * MIXED_DML (house rule, SCRUM487 shape): setup writes (User,
 * PermissionSetAssignment) run first in system context; every non-setup write
 * (the config fixture row, the marketing write control) runs INSIDE a
 * runAs savepoint — the fixture as the test runner (admin), who has full CRUD
 * without any delete PS.
 *
 * Grants under test (measured from the deployed PS metadata):
 *   SCRUM516_LeadScore_Read   : Lead_Score__c / Lead_Score_Reason__c
 *                               readable=true editable=false (AC8);
 *                               config Match_Value/Band_* readable=true
 *                               editable=false (OP-1/R1: reps read the points);
 *                               object Lead_Score_Config__c allowRead only.
 *   SCRUM516_LeadScore_Config : config readable+editable (no delete) -> the
 *                               marketing write control (AC2).
 *
 * @author developer-agent
 * @date 2026-12-08
 */
@isTest
private class SCRUM516LeadScoreFlsTest {

    private static Profile stdUser;

    private static User adminUser;

    private static void baseSetup() {
        // SOQL only — no DML here (MIXED_DML house rule).
        stdUser = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    }

    private static User mkUser(String n) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdUser.Id,
            LastName = 'SCRUM-516 ' + n,
            Alias = ('s516f' + n).left(8),
            Email = 'scr516f_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr516f_' + n + '_' + stamp + '@example.invalid',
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

    // Running user = the test runner (System Administrator here). The config
    // fixture runs inside this savepoint: full CRUD without a delete PS, and
    // the non-setup DML stays inside runAs (MIXED_DML house rule).
    private static User admin() {
        if (adminUser == null) {
            adminUser = new User(Id = UserInfo.getUserId());
        }
        return adminUser;
    }

    // ---- describe helpers: read INSIDE runAs, assert OUTSIDE the try -------
    private static Boolean leadObjAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Lead.SObjectType.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean scoreAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Lead.Lead_Score__c.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean scoreUpdateableBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Lead.Lead_Score__c.getDescribe().isUpdateable(); }
        return r;
    }

    private static Boolean matchValueAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) {
            r = Lead_Score_Config__c.Match_Value__c.getDescribe().isAccessible();
        }
        return r;
    }

    private static Boolean matchValueUpdateableBy(User u) {
        Boolean r = false;
        System.runAs(u) {
            r = Lead_Score_Config__c.Match_Value__c.getDescribe().isUpdateable();
        }
        return r;
    }

    // ----------------------------------------------------------------------
    // PRECONDITION: the Standard User reads the Lead OBJECT. Without it every
    // field negative below would be green for the wrong reason (missing Lead
    // CRUD, not missing FLS). House SCRUM472/515.
    // ----------------------------------------------------------------------
    @isTest
    static void precondition_standardUser_readsLeadObject() {
        baseSetup();
        User u = mkUser('pre');
        System.assert(
            leadObjAccessibleBy(u),
            'Precondition: the Standard User has no object-level Lead access — '
                + 'the FLS negatives below would then test missing CRUD, not '
                + 'missing FLS. A test-local Lead-object-access PS is needed '
                + 'then (house SCRUM442/451/467).');
    }

    // ----------------------------------------------------------------------
    // T1 / AC6 NEGATIVE: no PS at all -> the score field is invisible AND not
    // writable. (House 505/515: describe-only, the reliable FLS wall.)
    // ----------------------------------------------------------------------
    @isTest
    static void noPs_scoreField_invisible_and_unwritable() {
        baseSetup();
        User u = mkUser('nops');
        System.assert(leadObjAccessibleBy(u),
            'Precondition: Standard User must read Lead, else the wall below '
                + 'is missing CRUD, not FLS.');
        System.assertEquals(false, scoreAccessibleBy(u),
            'T1/AC6: without any PS the score must NOT be readable.');
        System.assertEquals(false, scoreUpdateableBy(u),
            'T1/AC6: without any PS the score must NOT be writable.');
    }

    // ----------------------------------------------------------------------
    // AC8: the Read PS grants the score fields READABLE but editable=false —
    // nobody edits them by hand; only the system (Apex DML, SCRUM-436) writes
    // them. Positive read + negative write, both via describe under runAs.
    // ----------------------------------------------------------------------
    @isTest
    static void ac8_readPs_scoreReadableButNotEditable() {
        baseSetup();
        User u = mkUser('ac8');
        assign(lookupPs('SCRUM516_LeadScore_Read'), u.Id); // setup DML first
        System.assert(leadObjAccessibleBy(u),
            'Precondition: the Read-PS user must read Lead.');
        System.assertEquals(true, scoreAccessibleBy(u),
            'AC8: with SCRUM516_LeadScore_Read the score IS readable.');
        System.assertEquals(false, scoreUpdateableBy(u),
            'AC8: the score must NOT be editable by hand (editable=false).');
    }

    // ----------------------------------------------------------------------
    // AC7 (OP-1/R1): a user WITHOUT the Config PS reads the point values but
    // cannot change them. Match_Value__c carries an explicit fieldPermission
    // (readable=true editable=false) in the Read PS — the unambiguous probe.
    // ----------------------------------------------------------------------
    @isTest
    static void ac7_readPs_configReadableButNotEditable() {
        baseSetup();
        User u = mkUser('ac7');
        assign(lookupPs('SCRUM516_LeadScore_Read'), u.Id); // setup DML first
        System.assertEquals(true, matchValueAccessibleBy(u),
            'AC7/OP-1: a rep reads the config point values.');
        System.assertEquals(false, matchValueUpdateableBy(u),
            'AC7: a rep without the Config PS must NOT change them.');
    }

    // ----------------------------------------------------------------------
    // AC2 positive control: WITH the Config PS the marketing user writes the
    // point values — so the refusals above are a permission fact, not a broken
    // fixture. The write is a real DML inside runAs (Config PS = edit), the
    // fixture row is created in the admin savepoint. Config trigger enqueues a
    // rebuild; no stopTest here, so it does not run (this proves the WRITE
    // permission only, not the rebuild).
    // ----------------------------------------------------------------------
    @isTest
    static void configPs_marketingUser_canWritePointValues() {
        baseSetup();
        User u = mkUser('mkt');
        assign(lookupPs('SCRUM516_LeadScore_Read'), u.Id);   // setup DML first
        assign(lookupPs('SCRUM516_LeadScore_Config'), u.Id); // setup DML first
        System.assertEquals(true, matchValueUpdateableBy(u),
            'AC2: with SCRUM516_LeadScore_Config marketing CAN edit the points.');
        // Fixture row in the admin savepoint (non-setup DML inside runAs).
        System.runAs(admin()) {
            insert new Lead_Score_Config__c(
                Signal__c = 'Industry', Match_Value__c = 'Technology',
                Points__c = 15);
        }
        Id rowId = [SELECT Id FROM Lead_Score_Config__c LIMIT 1].Id;
        System.runAs(u) {
            Lead_Score_Config__c row =
                [SELECT Points__c FROM Lead_Score_Config__c WHERE Id = :rowId];
            row.Points__c = 30;
            update row; // must not throw — Config PS carries edit
        }
        Lead_Score_Config__c after =
            [SELECT Points__c FROM Lead_Score_Config__c WHERE Id = :rowId];
        System.assertEquals(30, after.Points__c.intValue(),
            'AC2: marketing changed the point value without IT.');
    }
}
