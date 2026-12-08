/**
 * [SCRUM-516] FLS / negative-access fixtures (AC7, AC8, T1 support).
 *
 * What this class proves in APEX (the UI-level negatives belong to the
 * Tester's Playwright run):
 *  - AC8: the Read PS grants the score fields readable + editable=false; a
 *    user-mode write attempt on Lead_Score__c must be refused (house 449:
 *    "fields being inaccessible").
 *  - AC7 (OP-1/R1 refined): a user WITHOUT the Config PS may READ the point
 *    values but must not be able to WRITE them.
 *  - Positive controls: the Read PS user reads score+config fields; a user
 *    WITH the Config PS writes them — so a refusal is a permission fact, not
 *    a broken fixture.
 *
 * MIXED_DML (house rule): setup writes (User, PermissionSetAssignment,
 * config fixture) strictly before the first business write; business DML and
 * SOQL inside System.runAs.
 *
 * @author developer-agent
 * @date 2026-12-08
 */
@isTest
public class SCRUM516LeadScoreFlsTest {

    private static Id psRead;
    private static Id psConfig;
    private static Profile stdUser;

    private static void baseSetup() {
        psRead = lookupPs('SCRUM516_LeadScore_Read');
        psConfig = lookupPs('SCRUM516_LeadScore_Config');
        stdUser = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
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
        insert u;
        return u;
    }

    private static void assign(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId, PermissionSetId = psId);
    }

    // ----------------------------------------------------------------------
    // Positive: the Read PS user reads the score fields AND the config values
    // (OP-1/R1: config READ for every user with lead access).
    // ----------------------------------------------------------------------
    @isTest
    static void readPs_user_readsScoreAndConfigFields() {
        baseSetup();
        User u = mkUser('read');
        assign(psRead, u.Id);
        // Config fixture AFTER setup DML (MIXED_DML house rule).
        insert new Lead_Score_Config__c(
            Signal__c = 'Industry', Match_Value__c = 'Technology',
            Points__c = 15);
        Id leadId;
        System.runAs(u) {
            Lead l = new Lead(
                Company = 'TEST-516-FLSREAD', LastName = 'Scoring',
                Status = 'Open - Not Contacted');
            insert l;
            leadId = l.Id;
            // Reading both new fields must work under the Read PS:
            Lead check = [SELECT Lead_Score__c, Lead_Score_Reason__c
                          FROM Lead WHERE Id = :leadId];
            // The config values are readable too (OP-1/R1):
            List<Lead_Score_Config__c> rows =
                [SELECT Signal__c, Match_Value__c, Points__c
                 FROM Lead_Score_Config__c];
            System.assert(!rows.isEmpty(), 'config fixture must be visible');
        }
    }

    // ----------------------------------------------------------------------
    // AC8: nobody edits the score fields by hand — a user-mode write attempt
    // under the Read PS (editable=false) must be refused.
    // ----------------------------------------------------------------------
    @isTest
    static void ac8_readPsUser_cannotManuallyWriteScoreField() {
        baseSetup();
        User u = mkUser('ac8');
        assign(psRead, u.Id);
        Id leadId;
        System.runAs(u) {
            Lead l = new Lead(
                Company = 'TEST-516-AC8', LastName = 'Scoring',
                Status = 'Open - Not Contacted');
            insert l;
            leadId = l.Id;
        }
        // The manual attempt: fresh sObject, Id + the field only.
        Boolean refused = false;
        String diag = 'not-run';
        System.runAs(u) {
            Schema.DescribeFieldResult d =
                Schema.sObjectType.Lead.fields.Lead_Score__c;
            diag = 'accessible=' + d.isAccessible()
                 + ' updateable=' + d.isUpdateable();
            try {
                update new Lead(Id = leadId, Lead_Score__c = 99);
            } catch (Exception e) {
                refused = true;
                System.assert(
                    e.getMessage().contains('inaccessible')
                        || e.getMessage().toLowerCase().contains('permission'),
                    'expected an FLS refusal, got: ' + e.getMessage());
            }
        }
        System.assert(refused,
            'AC8: a sales user must not be able to write the score field ['
                + diag + ']');
        // And the value stayed untouched (the system wrote 0 on insert):
        Lead check = [SELECT Lead_Score__c FROM Lead WHERE Id = :leadId];
        System.assertNotEquals(99, check.Lead_Score__c,
            'AC8: the manual value must not have landed');
    }

    // ----------------------------------------------------------------------
    // AC7 (OP-1/R1): a user WITHOUT the Config PS reads the point values but
    // cannot change them.
    // ----------------------------------------------------------------------
    @isTest
    static void ac7_readPsUser_cannotWriteConfigValues() {
        baseSetup();
        User u = mkUser('ac7');
        assign(psRead, u.Id); // read only — NO Config PS
        // Config fixture AFTER setup DML (MIXED_DML house rule).
        insert new Lead_Score_Config__c(
            Signal__c = 'Industry', Match_Value__c = 'Technology',
            Points__c = 15);
        Id rowId = [SELECT Id FROM Lead_Score_Config__c LIMIT 1].Id;
        Boolean refused = false;
        System.runAs(u) {
            // Reading is allowed (OP-1/R1):
            Lead_Score_Config__c row =
                [SELECT Points__c FROM Lead_Score_Config__c WHERE Id = :rowId];
            System.assertEquals(15, row.Points__c.intValue());
            // Changing is refused:
            try {
                row.Points__c = 999;
                update row;
            } catch (Exception e) {
                refused = true;
            }
        }
        System.assert(refused,
            'AC7: a user without the Config PS must not change point values');
        Lead_Score_Config__c after =
            [SELECT Points__c FROM Lead_Score_Config__c WHERE Id = :rowId];
        System.assertEquals(15, after.Points__c.intValue(),
            'AC7: the value must be unchanged');
    }

    // ----------------------------------------------------------------------
    // Positive control: WITH the Config PS the same write succeeds — the
    // refusal above is a permission fact, not a broken fixture.
    // ----------------------------------------------------------------------
    @isTest
    static void configPs_marketingUser_canWriteConfigValues() {
        baseSetup();
        User u = mkUser('mkt');
        assign(psRead, u.Id);
        assign(psConfig, u.Id);
        // Config fixture AFTER setup DML (MIXED_DML house rule).
        insert new Lead_Score_Config__c(
            Signal__c = 'Industry', Match_Value__c = 'Technology',
            Points__c = 15);
        Id rowId = [SELECT Id FROM Lead_Score_Config__c LIMIT 1].Id;
        System.runAs(u) {
            Lead_Score_Config__c row =
                [SELECT Points__c FROM Lead_Score_Config__c WHERE Id = :rowId];
            row.Points__c = 30;
            update row; // must not throw
        }
        Lead_Score_Config__c after =
            [SELECT Points__c FROM Lead_Score_Config__c WHERE Id = :rowId];
        System.assertEquals(30, after.Points__c.intValue(),
            'Marketing must be able to change point values (AC2)');
    }

    // ----------------------------------------------------------------------
    // T1 support: a user WITHOUT any PS cannot even read the score fields
    // (house 505: "No such column" for a user without the field grant).
    // ----------------------------------------------------------------------
    @isTest
    static void noPs_user_cannotReadScoreField() {
        baseSetup();
        User u = mkUser('nops');
        Id leadId;
        System.runAs(u) {
            Lead l = new Lead(
                Company = 'TEST-516-NOP', LastName = 'Scoring',
                Status = 'Open - Not Contacted');
            insert l;
            leadId = l.Id;
        }
        Boolean refused = false;
        String diag = 'not-run';
        System.runAs(u) {
            Schema.DescribeFieldResult d =
                Schema.sObjectType.Lead.fields.Lead_Score__c;
            diag = 'accessible=' + d.isAccessible()
                 + ' updateable=' + d.isUpdateable();
            try {
                List<Lead> rows = [SELECT Lead_Score__c FROM Lead
                                   WHERE Id = :leadId];
            } catch (Exception e) {
                refused = true;
                System.assert(
                    e.getMessage().contains('No such column')
                        || e.getMessage().contains('inaccessible'),
                    'expected an FLS read refusal, got: ' + e.getMessage());
            }
        }
        System.assert(refused,
            'a user without the Read PS must not see the score field ['
                + diag + ']');
    }
}