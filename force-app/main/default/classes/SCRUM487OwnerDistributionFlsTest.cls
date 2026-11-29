/**
 * [SCRUM-487] AC17 · negative and positive Permission-Set test in one class
 * (house SCRUM442SatisfactionFlsTest).
 *
 * WHY BOTH HALVES IN ONE CLASS AND IN THIS ORDER: deploying a Permission Set
 * grants nothing — it has to be ASSIGNED, and a feature that is live but
 * invisible has failed six times in this repo (SCRUM-382/386/388/390/394/398).
 * The negative half first, so a missing grant cannot be mistaken for a green.
 *
 * A-8/F-8: reading ANOTHER user's config records obeys record visibility and
 * field FLS for the acting user (measured as a real failure in SCRUM-449). A
 * user who cannot read the region table therefore gets NO automatic owner —
 * the distribution must never guess a region.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
@isTest
public class SCRUM487OwnerDistributionFlsTest {
    private static String tag = null;
    private static User restricted = null;
    private static User regionRep = null;
    private static User fallbackUser = null;
    private static Id regionId = null;

    private static User mkTestUser(String n) {
        String clean = n.replaceAll('[^A-Za-z0-9]', '');
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'SCRUM-487 ' + n,
            Alias = ('s487' + n).left(8),
            Email = 'scr487_' + clean + '_' + stamp + '@example.invalid',
            Username = 'scr487_' + clean + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }

    private static Id lookupPsId(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName + ' is deployed'
        );
        return found[0].Id;
    }

    private static void assignPs(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = psId
        );
    }

    // setup DML strictly first (mixed DML, house CI red otherwise)
    // withFallback=false leaves the config INCOMPLETE: no SalesLeadFallback__c
    // row exists, so no person can be chosen at all. That is the failure mode
    // the org can actually reach — an FLS-only negative is not reachable here,
    // because the config objects are custom CMOM records every user can see
    // (SCRUM-449 lesson: a probe that cannot fail under the hypothesis proves
    // nothing; the trigger also runs in system mode, not as the runAs user).
    private static void setup(Boolean withFallback) {
        tag = 'TEST-SCRUM-487-FLS-'
            + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute());
        Id configSet = lookupPsId('SCRUM487_Config_Set');
        Id configRead = lookupPsId('SCRUM487_Config_Read');
        Id traceRead = lookupPsId('SCRUM487_Lead_Trace_Read');
        Id traceSystem = lookupPsId('SCRUM487_Trace_System');

        // the config records are created by the test-running user, so that user
        // needs the write grants (assigned to the CLI target user by the PS step)

        restricted = mkTestUser(tag + '-X');
        regionRep = mkTestUser(tag + '-R');
        fallbackUser = mkTestUser(tag + '-F');

        // grants: the sales users hold the bundle, the restricted user holds none
        assignPs(configSet, regionRep.Id);
        assignPs(configRead, regionRep.Id);
        assignPs(traceRead, regionRep.Id);
        assignPs(traceSystem, regionRep.Id);
        assignPs(configSet, fallbackUser.Id);
        assignPs(configRead, fallbackUser.Id);
        assignPs(traceRead, fallbackUser.Id);
        assignPs(traceSystem, fallbackUser.Id);

        // Non-setup DML (the CMOM config rows) inside a savepoint.
        System.runAs(regionRep) {
        SalesRegionAssignment__c r = new SalesRegionAssignment__c(
            Region_Name__c = 'TEST-SCRUM-487-F',
            Postal_Areas__c = '94'
        );
        insert r;
        regionId = r.Id;

        DiscountApprovalManager__c row = new DiscountApprovalManager__c();
        row.Rep__c = regionRep.Id;
        row.Region__c = regionId;
        row.Rotation_Seq__c = 1;
        insert row;

        if (withFallback) {
            SalesLeadFallback__c fb = new SalesLeadFallback__c(
                Fallback_User__c = fallbackUser.Id
            );
            insert fb;
        }
        }
    }

    private static Lead mkLead(String postal) {
        return new Lead(
            Company = tag + ' Fls ' + postal,
                LastName = 'TEST-SCRUM-487',
            PostalCode = postal,
            Status = 'Open - Not Contacted'
        );
    }

    private static Lead readBack(String postal) {
        String likeName = '%' + tag + ' fls%';
        List<Lead> got = [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c
            FROM Lead
            WHERE Company LIKE :likeName AND PostalCode = :postal
        ];
        System.assertEquals(1, got.size(), 'fixture: exactly one lead per postal code');
        return got[0];
    }

    // ======================================================================
    // AC17 negative · a user who cannot read the config gets NO owner
    // ======================================================================
        @isTest
    static void ac17_negative_config_incomplete() {
        setup(false);
        // a postal code that resolves to no region AND no fallback row: nobody
        // can be chosen. The lead must keep its creator and say why on the trace
        // field — never a made-up region reason, never a silent green.
        System.runAs(restricted) {
            Lead l = mkLead('00000');
            insert l;
        }
        Lead after = readBack('00000');
        System.assertEquals(restricted.Id, after.OwnerId,
            'AC17: no colleague was assigned; the creator stays');
        System.assertEquals('Config_Zugang', after.Owner_Distribution__c,
            'AC17: the failure is visible to sales management');
        System.assertEquals(true, after.Owner_Distributed__c == null
            || after.Owner_Distributed__c == false,
            'AC17: no automatic owner was claimed');
    }

    // ======================================================================
    // AC17 positive · the same user, same fixture, with the grants
    // ======================================================================
        @isTest
    static void ac17_positive_voll_granted() {
        setup(true);
        Id configRead = lookupPsId('SCRUM487_Config_Read');
        Id traceRead = lookupPsId('SCRUM487_Lead_Trace_Read');
        Id traceSystem = lookupPsId('SCRUM487_Trace_System');
        assignPs(configRead, restricted.Id);
        assignPs(traceRead, restricted.Id);
        assignPs(traceSystem, restricted.Id);

        System.runAs(restricted) {
            Lead l = mkLead('94101');
            insert l;
        }
        Lead after = readBack('94101');
        System.assertEquals(regionRep.Id, after.OwnerId,
            'AC17 positive: with the grants the region colleague holds it');
        System.assertEquals('Region', after.Owner_Distribution__c,
            'AC17 positive: the reason is the region rule');
        System.assertEquals('TEST-SCRUM-487-F', after.Owner_Region__c,
            'AC17 positive: the postal code resolved to the region');
        System.assertEquals(true, after.Owner_Distributed__c,
            'AC17 positive: an automatic owner');
    }

    // ======================================================================
    // AC17 negative tier 1 / the FLS half: a user that holds NONE of the four
    // Permission Sets does not SEE the trace fields and the fallback person.
    // Measured route (Architect, 29.11.): 'Sales User' as a profile is not a
    // Permission Set (SELECT Name FROM PermissionSet WHERE Name='Sales User'
    // -> 0 rows), and the fixture's '-X' user holds no PS at all. The probe is
    // getDescribe under that user — falsifiable in both directions (the house
    // trap: System.assert(false) in a try/catch proves nothing, SCRUM-430/470).
    // ======================================================================
    @isTest
    static void ac17_negative_fl_described() {
        setup(true);
        Test.startTest();
        Boolean readRefused = false;
        System.runAs(restricted) {
            System.assertEquals(false,
                Lead.Owner_Distribution__c.getDescribe().isAccessible(),
                'AC17 FLS negative: the trace reason is invisible without the PS');
            System.assertEquals(false,
                Lead.Owner_Distributed__c.getDescribe().isAccessible(),
                'AC17 FLS negative: the automatic-owner flag is invisible');
            System.assertEquals(false,
                Lead.Takeover_Count__c.getDescribe().isAccessible(),
                'AC17 FLS negative: the takeover counter is invisible');
            System.assertEquals(false,
                Lead.Takeover_Count__c.getDescribe().isUpdateable(),
                'AC17 FLS negative: the counter is not writable by this user');
            System.assertEquals(false,
                SalesLeadFallback__c.Fallback_User__c.getDescribe().isAccessible(),
                'AC17 FLS negative: the fallback person is invisible');
        String likeAll = '%' + tag + ' fls%';
        try {
            List<Lead> seen = [
                SELECT Id, Owner_Distribution__c FROM Lead
                WHERE Company LIKE :likeAll
                WITH USER_MODE
            ];
                System.assertEquals(0, seen.size(),
                    'AC17 FLS negative: a read of the invisible field returned rows');
            } catch (QueryException readErr) {
                readRefused = true;
                System.assert(String.valueOf(readErr.getMessage())
                    .contains('Owner_Distribution__c'),
                    'AC17 FLS negative: the refusal names the field (so it is a '
                    + 'permission, not a missing field)');
            }
        }
        System.assertEquals(true, readRefused,
            'AC17 FLS negative: the SOQL read of the invisible field throws');
        System.runAs(regionRep) {
            System.assertEquals(true,
                Lead.Owner_Distribution__c.getDescribe().isAccessible(),
                'AC17 FLS: the same field IS visible to the holder of the bundle');
            System.assertEquals(true,
                SalesLeadFallback__c.Fallback_User__c.getDescribe().isAccessible(),
                'AC17 FLS: the fallback person is visible to the holder');
        }
        Test.stopTest();
    }
}
