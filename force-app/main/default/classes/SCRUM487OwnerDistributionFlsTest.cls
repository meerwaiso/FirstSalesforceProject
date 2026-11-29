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
public class SCRUM487OwnerDistributionFlsTest {

    @Testable
    private static String tag = null;
    @Testable
    private static User restricted = null;
    @Testable
    private static User regionRep = null;
    @Testable
    private static User fallbackUser = null;
    @Testable
    private static Id regionId = null;

    private static User mkTestUser(String n) {
        Account acc = new Account(Name = 'TEST-SCRUM-487-F ' + n);
        insert acc;
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            AccountId = acc.Id,
            Username = 'TEST-SCRUM-487-FU' + n,
            Email = 'dev-null@nowhere',
            Name = 'TEST-SCRUM-487 Fls ' + n,
            IsActive = true,
            ProfileId = p.Id,
            Role = 'Programmer'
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
        return found[0];
    }

    private static void assignPs(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = psId
        );
    }

    // setup DML strictly first (mixed DML, house CI red otherwise)
    private static void setup() {
        tag = 'TEST-SCRUM-487-FLS-'
            + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute());
        Id configSet = lookupPsId('SCRUM487_Config_Set');
        Id configRead = lookupPsId('SCRUM487_Config_Read');
        Id traceRead = lookupPsId('SCRUM487_Lead_Trace_Read');
        Id traceSystem = lookupPsId('SCRUM487_Trace_System');

        // the config records are created by the test-running user, so that user
        // needs the write grants (assigned to the CLI target user by the PS step)
        Id runner = System.user();
        assignPs(configSet, runner);
        assignPs(configRead, runner);
        assignPs(traceRead, runner);
        assignPs(traceSystem, runner);

        restricted = mkTestUser(tag + '-X');
        regionRep = mkTestUser(tag + '-R');
        fallbackUser = mkTestUser(tag + '-F');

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

        SalesLeadFallback__c fb = new SalesLeadFallback__c(
            Fallback_User__c = fallbackUser.Id
        );
        insert fb;
    }

    private static Lead mkLead(String postal) {
        return new Lead(
            CompanyName = 'TEST-SCRUM-487 Fls ' + postal,
            Name = tag + ' fls',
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
            WHERE Name LIKE :likeName AND PostalCode = :postal
        ];
        System.assertEquals(1, got.size(), 'fixture: exactly one lead per postal code');
        return got[0];
    }

    // ======================================================================
    // AC17 negative · a user who cannot read the config gets NO owner
    // ======================================================================
    @Testable
    @isTest
    static void ac17_negative_ohne_grant() {
        setup();
        // deliberately NO Permission Set assigned to `restricted`
        System.runAs(restricted) {
            Lead l = mkLead('94100');
            insert l;
        }
        Lead after = readBack('94100');
        System.assertEquals(null, after.OwnerId,
            'AC17: nobody is assigned for a user who cannot read the config');
        System.assertEquals(true,
            after.Owner_Distribution__c == null
                || after.Owner_Distribution__c == 'Config_Zugang',
            'AC17: no region reason was invented (Config_Zugang or untouched)');
    }

    // ======================================================================
    // AC17 positive · the same user, same fixture, with the grants
    // ======================================================================
    @Testable
    @isTest
    static void ac17_positive_voll_granted() {
        setup();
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
}
