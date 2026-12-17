/**
 * [SCRUM-536] AC7 · the FLS pair for the new grants - negative first (house
 * SCRUM-442/487): a user who holds NO Permission Set sees none of the new
 * fields, and the mechanism decides NOTHING for their leads (the countable
 * Config_Zugang state, ADR-8 - never a silent green that behaves dead). The
 * positive half proves the bundle actually reads the country mapping and
 * distributes by it.
 *
 * New grants in scope: SalesRegionAssignment__c.Countries__c (Config_Read
 * read / Config_Set edit) and the Absence__c read on SCRUM487_Trace_System
 * (objectPermission allowRead + three fieldPermissions). Absence__c is
 * measured OWD Private: field FLS alone would silently return 0 absence
 * windows - the SCRUM-449 trap - hence the object read as well.
 *
 * @author developer-agent
 * @date 2026-12-16
 */
@isTest
public class SCRUM536FairDistributionFlsTest {
    private static String tag = null;
    private static User restricted = null;
    private static User rep = null;

    private static final String REGION_F = 'TEST-SCRUM-536-F';

    private static User mkTestUser(String n) {
        String clean = n.replaceAll('[^A-Za-z0-9]', '');
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'SCRUM-536 ' + n,
            Alias = ('s536' + n).left(8),
            Email = 'scr536_' + clean + '_' + stamp + '@example.invalid',
            Username = 'scr536_' + clean + '_' + stamp + '@example.invalid',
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

    // setup DML strictly first (mixed DML, house CI red otherwise); the
    // fixture config rows are business DML and join the runAs savepoint.
    private static void setup() {
        tag = 'TEST-SCRUM-536-FLS-'
            + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute())
            + String.valueOf(DateTime.now().second());
        Id configSet = lookupPsId('SCRUM487_Config_Set');
        Id configRead = lookupPsId('SCRUM487_Config_Read');
        Id traceRead = lookupPsId('SCRUM487_Lead_Trace_Read');
        Id traceSystem = lookupPsId('SCRUM487_Trace_System');
        // The house absence grants (SCRUM-488 fixture pattern): the bundle
        // holder must be able to read the absence windows, and the fixture
        // proves 457 Read/Write is the measured-working grant state.
        Id absenceRead = lookupPsId('SCRUM457_AbsenceRead');
        Id absenceWrite = lookupPsId('SCRUM457_AbsenceWrite');

        restricted = mkTestUser(tag + '-X'); // holds NOTHING
        rep = mkTestUser(tag + '-R');        // holds the sales bundle
        assignPs(configSet, rep.Id);
        assignPs(configRead, rep.Id);
        assignPs(traceRead, rep.Id);
        assignPs(traceSystem, rep.Id);
        assignPs(absenceRead, rep.Id);
        assignPs(absenceWrite, rep.Id);

        System.runAs(rep) {
            SalesRegionAssignment__c r = new SalesRegionAssignment__c(
                Region_Name__c = REGION_F,
                Postal_Areas__c = '94',
                Countries__c = 'Germany, Austria'
            );
            insert r;
            DiscountApprovalManager__c row = new DiscountApprovalManager__c();
            row.Rep__c = rep.Id;
            row.Region__c = r.Id;
            row.Rotation_Seq__c = 1;
            insert row;
        }
    }

    private static Lead readBack(String companyPart) {
        // SOQL binds a variable, never an expression (measured: "Missing ']'
        // at '+'") - the pattern is concatenated BEFORE the query, house
        // pattern from the 487 readBack.
        String likePattern = '%' + tag + ' ' + companyPart + '%';
        List<Lead> got = [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c
            FROM Lead
            WHERE Company LIKE :likePattern
        ];
        System.assertEquals(1, got.size(), 'fixture: exactly one lead');
        return got[0];
    }

    // ======================================================================
    // Negative half 1 · the describe level: without the grants NONE of the
    // new fields is accessible. Falsifiable (house trap: System.assert(false)
    // in a try/catch proves nothing, SCRUM-430/470).
    // SPLIT from the positive half into its own transaction: the combined
    // method measured false on the POSITIVE side in validate
    // 0AfWU00000dznjh0AA and 0AfWU00000dzp7B0AQ even though fls03 (same
    // bundle, separate transaction) distributed by the country rule - the
    // describe results of the negative runAs block were served to the
    // positive block (describe cache across runAs in one transaction), and
    // one scenario per method is house hygiene regardless.
    // ======================================================================
    @isTest
    static void fls01a_describe_without_grants() {
        setup();
        Test.startTest();
        System.runAs(restricted) {
            System.assertEquals(false,
                SalesRegionAssignment__c.Countries__c.getDescribe().isAccessible(),
                'AC7 negative: the country mapping is invisible without the PS');
            System.assertEquals(false,
                Absence__c.Absent_User__c.getDescribe().isAccessible(),
                'AC7 negative: the absence window is invisible without the PS');
            System.assertEquals(false,
                Absence__c.Start__c.getDescribe().isAccessible(),
                'AC7 negative: the absence start is invisible without the PS');
            System.assertEquals(false,
                Absence__c.End__c.getDescribe().isAccessible(),
                'AC7 negative: the absence end is invisible without the PS');
        }
        Test.stopTest();
    }

    // ======================================================================
    // Positive half · with the bundle every field is accessible - measured
    // in its own transaction (see fls01a for why).
    // ======================================================================
    @isTest
    static void fls01b_describe_with_bundle() {
        setup();
        Test.startTest();
        System.runAs(rep) {
            System.assertEquals(true,
                SalesRegionAssignment__c.Countries__c.getDescribe().isAccessible(),
                'AC7 positive: the holder of the bundle reads the mapping');
            System.assertEquals(true,
                Absence__c.Absent_User__c.getDescribe().isAccessible(),
                'AC7 positive: the holder reads the absence window');
            System.assertEquals(true,
                Absence__c.Start__c.getDescribe().isAccessible(),
                'AC7 positive: the holder reads the absence start');
            System.assertEquals(true,
                Absence__c.End__c.getDescribe().isAccessible(),
                'AC7 positive: the holder reads the absence end');
        }
        Test.stopTest();
    }

    // ======================================================================
    // Negative half 2 · the behaviour level: a user who holds no PS gets NO
    // automatic owner - the FLS gate (ADR-8) fires before any distribution,
    // and the lead says why on the trace field. The creator keeps the lead.
    // ======================================================================
    @isTest
    static void fls02_restricted_user_decides_nothing() {
        setup();
        System.runAs(restricted) {
            insert new Lead(
                Company = tag + ' fls-neg',
                LastName = 'TEST-SCRUM-536',
                Country = 'Germany',
                PostalCode = '94100',
                Status = 'Open - Not Contacted'
            );
        }
        Lead after = readBack('fls-neg');
        System.assertEquals(restricted.Id, after.OwnerId,
            'AC7 negative: no colleague was assigned; the creator stays');
        System.assertEquals('Config_Zugang', after.Owner_Distribution__c,
            'AC7 negative: the failure is visible to sales management');
        System.assertEquals(true, after.Owner_Distributed__c == null
            || after.Owner_Distributed__c == false,
            'AC7 negative: no automatic owner was claimed');
    }

    // ======================================================================
    // Positive half · the same fixture, the same country - a user WITH the
    // bundle is distributed by the country mapping (reason 'Country').
    // ======================================================================
    @isTest
    static void fls03_bundle_holder_distributes_by_country() {
        setup();
        System.runAs(rep) {
            insert new Lead(
                Company = tag + ' fls-pos',
                LastName = 'TEST-SCRUM-536',
                Country = 'Germany',
                PostalCode = '94100',
                Status = 'Open - Not Contacted'
            );
        }
        Lead after = readBack('fls-pos');
        System.assertEquals(rep.Id, after.OwnerId,
            'AC7 positive: the region colleague holds the lead');
        System.assertEquals('Country', after.Owner_Distribution__c,
            'AC7 positive: the country rule resolved it (mapping readable)');
        System.assertEquals(REGION_F, after.Owner_Region__c,
            'AC7 positive: DE resolved to the fixture region');
        System.assertEquals(true, after.Owner_Distributed__c,
            'AC7 positive: an automatic owner');
    }
}