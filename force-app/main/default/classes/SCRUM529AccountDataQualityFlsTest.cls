/**
 * [SCRUM-529] FLS positive + negative proof for the three new Account fields
 * and the config object — AC (Reps sehen Score + Lücken), AC5 (nur Sales Ops
 * ändert die Gewichtung), "Nur System schreibt" (score/gaps edit=false).
 *
 * House pattern SCRUM516LeadScoreFlsTest (live, green in CI):
 *   - a temp User on the "Standard User" profile, PS assigned INSIDE the test;
 *   - the negatives are asserted ONLY via getDescribe().isAccessible() /
 *     isUpdateable() READ inside System.runAs, asserted OUTSIDE any try.
 *     NO try/catch-SELECT or DML-write probes: house lesson 430/470/515 —
 *     they cannot fail reliably (Apex DML bypasses edit=false, SCRUM-436;
 *     a plain SOQL in runAs does not enforce field FLS);
 *   - PRECONDITION first: the Standard User has object-level Account access,
 *     else every field assert below would be green for the WRONG reason
 *     (missing Account CRUD, not missing FLS). House SCRUM472/515.
 *
 * MIXED_DML (house rule, SCRUM487/516 shape): setup writes (User,
 * PermissionSetAssignment) run first in system context; the non-setup write
 * (the config fixture row, the sales-ops write control) runs inside a
 * runAs(admin) savepoint — the fixture as the test runner, full CRUD without
 * a delete PS.
 *
 * Grants under test (measured from the deployed PS metadata):
 *   SCRUM529_AccountDataQuality_Read : Account.Data_Quality_Score__c and
 *       Data_Quality_Luecken__c readable=true editable=false; config object
 *       allowRead only; the five weight fields readable=true editable=false
 *       (R1/OP-1 house 516: reps read the weights, only Sales Ops edits);
 *   SCRUM529_AccountDataQuality_Config: config readable+editable (no delete),
 *       weight fields editable=true -> the sales-ops write control (AC5).
 *   The formula field Data_Quality_Anzeige__c carries NO fieldPermissions
 *   entry (formula fields are not FLS-settable, design §7 / measured 505a) —
 *   its visibility rides on the profile; the Tester's Playwright run proves
 *   the UI side.
 *
 * @author developer-agent
 * @date 2026-12-14
 */
@isTest
private class SCRUM529AccountDataQualityFlsTest {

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
            LastName = 'SCRUM-529 ' + n,
            Alias = ('s529f' + n).left(8),
            Email = 'scr529f_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr529f_' + n + '_' + stamp + '@example.invalid',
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
    // fixture runs inside this savepoint: full CRUD without a delete PS.
    private static User admin() {
        if (adminUser == null) {
            adminUser = new User(Id = UserInfo.getUserId());
        }
        return adminUser;
    }

    // ---- describe helpers: read INSIDE runAs, assert OUTSIDE the try -------
    private static Boolean accountObjAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Account.SObjectType.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean scoreAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Account.Data_Quality_Score__c.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean scoreUpdateableBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Account.Data_Quality_Score__c.getDescribe().isUpdateable(); }
        return r;
    }

    private static Boolean gapsAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Account.Data_Quality_Luecken__c.getDescribe().isAccessible(); }
        return r;
    }

    private static Boolean gapsUpdateableBy(User u) {
        Boolean r = false;
        System.runAs(u) { r = Account.Data_Quality_Luecken__c.getDescribe().isUpdateable(); }
        return r;
    }

    private static Boolean weightAccessibleBy(User u) {
        Boolean r = false;
        System.runAs(u) {
            r = Data_Quality_Config__c.Punkte_Branche__c.getDescribe().isAccessible();
        }
        return r;
    }

    private static Boolean weightUpdateableBy(User u) {
        Boolean r = false;
        System.runAs(u) {
            r = Data_Quality_Config__c.Punkte_Branche__c.getDescribe().isUpdateable();
        }
        return r;
    }

    // ----------------------------------------------------------------------
    // PRECONDITION: the Standard User reads the Account OBJECT. Without it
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
    // NEGATIVE: no PS at all -> the score/gaps fields are invisible AND not
    // writable (house 505/515: describe-only, the reliable FLS wall).
    // ----------------------------------------------------------------------
    @isTest
    static void noPs_scoreFields_invisible_and_unwritable() {
        baseSetup();
        User u = mkUser('nops');
        System.assert(accountObjAccessibleBy(u),
            'Precondition: Standard User must read Account, else the wall '
            + 'below is missing CRUD, not FLS.');
        System.assertEquals(false, scoreAccessibleBy(u),
            'without any PS the score must NOT be readable.');
        System.assertEquals(false, scoreUpdateableBy(u),
            'without any PS the score must NOT be writable.');
        System.assertEquals(false, gapsAccessibleBy(u),
            'without any PS the gaps list must NOT be readable.');
        System.assertEquals(false, weightAccessibleBy(u),
            'without any PS the config weights must NOT be readable.');
    }

    // ----------------------------------------------------------------------
    // AC (Reps sehen Score/Lücken) + "nur System schreibt": the Read PS
    // grants READABLE but editable=false — positive read, negative write.
    // ----------------------------------------------------------------------
    @isTest
    static void readPs_scoreReadableButNotEditable() {
        baseSetup();
        User u = mkUser('read');
        assign(lookupPs('SCRUM529_AccountDataQuality_Read'), u.Id); // setup first
        System.assert(accountObjAccessibleBy(u),
            'Precondition: the Read-PS user must read Account.');
        System.assertEquals(true, scoreAccessibleBy(u),
            'with SCRUM529_AccountDataQuality_Read the score IS readable.');
        System.assertEquals(false, scoreUpdateableBy(u),
            'the score must NOT be editable by hand (only the system writes).');
        System.assertEquals(true, gapsAccessibleBy(u),
            'the gaps list IS readable (the rep sees what is missing).');
        System.assertEquals(false, gapsUpdateableBy(u),
            'the gaps list must NOT be editable by hand.');
    }

    // ----------------------------------------------------------------------
    // AC5/OP-1 (house 516 R1): a user WITHOUT the Config PS reads the weight
    // values but cannot change them. Punkte_Branche__c carries an explicit
    // fieldPermission (readable=true editable=false) in the Read PS — the
    // unambiguous probe.
    // ----------------------------------------------------------------------
    @isTest
    static void ac5_readPs_configReadableButNotEditable() {
        baseSetup();
        User u = mkUser('ac5');
        assign(lookupPs('SCRUM529_AccountDataQuality_Read'), u.Id); // setup first
        System.assertEquals(true, weightAccessibleBy(u),
            'AC5/OP-1: a rep reads the config weight values.');
        System.assertEquals(false, weightUpdateableBy(u),
            'AC5: a user without the Config PS must NOT change the weights.');
    }

    // ----------------------------------------------------------------------
    // AC5 positive control: WITH the Config PS the sales-ops user edits the
    // weights — so the refusals above are a permission fact, not a broken
    // fixture. The write is a real DML inside runAs (Config PS = edit); the
    // fixture row is created in the admin savepoint. The config trigger
    // enqueues a rebuild; no stopTest here, so it does not run (this proves
    // the WRITE permission only, not the rebuild — the rebuild is proven in
    // SCRUM529AccountDataQualityTest.weightsChanged_rebuildRescoresAccounts).
    // ----------------------------------------------------------------------
    @isTest
    static void configPs_salesOpsUser_canWriteWeights() {
        baseSetup();
        User u = mkUser('soc');
        assign(lookupPs('SCRUM529_AccountDataQuality_Read'), u.Id);   // setup first
        assign(lookupPs('SCRUM529_AccountDataQuality_Config'), u.Id); // setup first
        System.assertEquals(true, weightUpdateableBy(u),
            'AC5: with SCRUM529_AccountDataQuality_Config sales ops CAN edit '
            + 'the weights.');
        // Fixture row in the admin savepoint (non-setup DML inside runAs).
        System.runAs(admin()) {
            insert new Data_Quality_Config__c(
                Name = 'Standard', Punkte_Branche__c = 20);
        }
        Id rowId = [SELECT Id FROM Data_Quality_Config__c LIMIT 1].Id;
        System.runAs(u) {
            Data_Quality_Config__c row =
                [SELECT Punkte_Branche__c FROM Data_Quality_Config__c
                 WHERE Id = :rowId];
            row.Punkte_Branche__c = 35;
            update row; // must not throw — Config PS carries edit
        }
        Data_Quality_Config__c after =
            [SELECT Punkte_Branche__c FROM Data_Quality_Config__c
             WHERE Id = :rowId];
        System.assertEquals(35, after.Punkte_Branche__c.intValue(),
            'AC5: sales ops changed the weight without IT.');
    }
}