/**
 * [SCRUM-536] AC1/AC2 · the country -> region mapping and the fairness bound.
 *
 * AC1: exactly one region per country, and no lead left region-less - the
 * country match resolves FIRST (ADR-2), the 487 postal rule stays as the
 * fallback, and a country claimed by two regions comes back marked '?!'
 * (countable in the report, never silently wrong - same collision shape as
 * the postal prefixes).
 *
 * AC2: 3 reps / 9 leads = 3 each, and the difference inside a region over two
 * runs never exceeds 1. The fixture count is real bulk (M15): one insert
 * statement of N records, the tally crosses the chunks.
 *
 * MEASURED FIELD NAME: the design doc says "Lead.CountryCode" - that field
 * does NOT exist. The org's Lead country field is `Country` (type string,
 * describe Test-Org 2026-12-16). MEASURED DATA SHAPE (O-6 resolved by the PO
 * 2026-12-16, read-only GROUP BY on BOTH orgs): Lead.Country holds country
 * NAMES, not ISO-2 codes. Prod (system of record): United States x19, France
 * x1, Japan x1, Taiwan x1, null 0. Test-Org holds the legacy 'USA' for the
 * same 19 leads - the fixtures use the PROD shape, not the Test-Org legacy
 * rows (Countries__c 'France' matches Country 'France'; 'United States' is
 * the unmapped fall-through in cm02).
 *
 * TRANSACTION ORDERING (house, measured in SCRUM-483/487): setup DML (Users,
 * PermissionSetAssignment) strictly first in System context, ALL business DML
 * (config rows, leads) inside one System.runAs savepoint of the same user.
 *
 * @author developer-agent
 * @date 2026-12-16
 */
@isTest
public class SCRUM536CountryMappingTest {
    private static String tag = null;

    // ---- fixture names (TEST-records in TEST-Org) -------------------------
    private static final String REGION_DACH = 'TEST-SCRUM-536-DACH';
    private static final String REGION_BENELUX = 'TEST-SCRUM-536-BENELUX';
    private static final String REGION_COLL = 'TEST-SCRUM-536-COLL';
    private static final String REGION_FR = 'TEST-SCRUM-536-FR';
    private static final String PREFIX_DACH = '94';
    private static final String PREFIX_BENELUX = '95';
    private static final String PREFIX_FR = '96';

    // ---- fixture users / config records -----------------------------------
    private static List<User> reps = null;
    private static Id regionDachId = null;
    private static Id psConfigSet = null;
    private static Id psConfigRead = null;
    private static Id psTraceRead = null;
    private static Id psTraceSystem = null;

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

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName
                + ' is deployed in Test-Org (SCRUM-536 deploy)'
        );
        return found[0].Id;
    }

    private static void assignPs(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = psId
        );
    }

    private static void giveSalesGrants(User u) {
        // The bundle a sales user holds in the released org (487 design AC8).
        assignPs(psConfigSet, u.Id);
        assignPs(psConfigRead, u.Id);
        assignPs(psTraceRead, u.Id);
        assignPs(psTraceSystem, u.Id);
    }

    private static Id fallbackQueueId() {
        List<Group> q = [SELECT Id FROM Group
                         WHERE DeveloperName = 'SalesOps_Fallback'
                           AND Type = 'Queue' LIMIT 1];
        System.assert(!q.isEmpty(),
            'precondition: queue SalesOps_Fallback is deployed (SCRUM-536)');
        return q[0].Id;
    }

    // ---- config-setup phase: users + grants in System context first --------
    private static void setupConfig(Integer dachReps, Boolean withCollision) {
        tag = 'TEST-SCRUM-536-CM-' + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute())
            + String.valueOf(DateTime.now().second());
        psConfigSet = lookupPs('SCRUM487_Config_Set');
        psConfigRead = lookupPs('SCRUM487_Config_Read');
        psTraceRead = lookupPs('SCRUM487_Lead_Trace_Read');
        psTraceSystem = lookupPs('SCRUM487_Trace_System');
        reps = new List<User>();
        for (Integer i = 0; i < dachReps; i++) {
            User u = mkTestUser(tag + '-R' + i);
            reps.add(u);
            giveSalesGrants(u);
        }
        // The Benelux rep: a fourth user so the country rule can be told from
        // the postal rule (their fixture postal prefixes differ).
        User beneluxRep = mkTestUser(tag + '-B');
        giveSalesGrants(beneluxRep);

        // Non-setup DML inside one savepoint (house ordering).
        System.runAs(reps[0]) {
            SalesRegionAssignment__c dach = new SalesRegionAssignment__c(
                Region_Name__c = REGION_DACH,
                Postal_Areas__c = PREFIX_DACH,
                Countries__c = 'Germany, Austria, Switzerland'
            );
            insert dach;
            regionDachId = dach.Id;
            SalesRegionAssignment__c bel = new SalesRegionAssignment__c(
                Region_Name__c = REGION_BENELUX,
                Postal_Areas__c = PREFIX_BENELUX,
                Countries__c = 'Netherlands, Belgium'
            );
            insert bel;
            if (withCollision) {
                SalesRegionAssignment__c coll = new SalesRegionAssignment__c(
                    Region_Name__c = REGION_COLL,
                    Countries__c = 'Germany'
                );
                insert coll;
            }
            for (Integer i = 0; i < dachReps; i++) {
                DiscountApprovalManager__c row = new DiscountApprovalManager__c();
                row.Rep__c = reps[i].Id;
                row.Region__c = regionDachId;
                row.Rotation_Seq__c = i + 1;
                insert row;
            }
            DiscountApprovalManager__c belRow = new DiscountApprovalManager__c();
            belRow.Rep__c = beneluxRep.Id;
            belRow.Region__c = bel.Id;
            belRow.Rotation_Seq__c = 1;
            insert belRow;
        }
    }

    // ---- business writes ----------------------------------------------------
    private static Lead mkLead(String country, String postal) {
        Lead l = new Lead(
            Company = tag,
            LastName = 'TEST-SCRUM-536',
            Status = 'Open - Not Contacted'
        );
        if (country != null) {
            l.Country = country;
        }
        if (postal != null) {
            l.PostalCode = postal;
        }
        return l;
    }

    private static void insertLeads(List<Lead> leads) {
        System.runAs(reps[0]) {
            insert leads;
        }
    }

    private static List<Lead> readBack() {
        String likeTag = '%' + tag + '%';
        return [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c, Country, PostalCode
            FROM Lead
            WHERE Company LIKE :likeTag
            ORDER BY Company
        ];
    }

    // ======================================================================
    // AC1 · the country match wins over the postal code: a lead from Germany with
    //       a Benelux postal code lands in DACH, reason 'Country'.
    // ======================================================================
    @isTest
    static void cm01_country_wins_over_postal() {
        setupConfig(3, false);
        List<Lead> leads = new List<Lead>();
        Lead l = mkLead('Germany', PREFIX_BENELUX + '100');
        l.Company = tag + ' cm01';
        leads.add(l);
        insertLeads(leads);
        Lead got = readBack()[0];
        System.assertEquals(REGION_DACH, got.Owner_Region__c,
            'AC1: the country resolved to DACH, not to the postal region');
        System.assertEquals('Country', got.Owner_Distribution__c,
            'AC1: the reason says the country rule resolved it');
        Set<Id> dachReps = new Set<Id>();
        for (User u : reps) { dachReps.add(u.Id); }
        System.assertEquals(true, dachReps.contains(got.OwnerId),
            'AC1: a DACH colleague holds the lead');
        System.assertEquals(true, got.Owner_Distributed__c,
            'AC1: an automatic owner');
    }

    // ======================================================================
    // AC1 · a lead without a mapped country keeps flowing through the postal
    //       rule (the 487 mechanism stays as the fallback - no lead left
    //       region-less).
    // ======================================================================
    @isTest
    static void cm02_unknown_country_falls_back_to_postal() {
        setupConfig(3, false);
        List<Lead> leads = new List<Lead>();
        Lead l = mkLead('United States', PREFIX_DACH + '100');
        l.Company = tag + ' cm02';
        leads.add(l);
        insertLeads(leads);
        Lead got = readBack()[0];
        System.assertEquals(REGION_DACH, got.Owner_Region__c,
            'AC1: the unmapped country fell through to the postal rule');
        System.assertEquals('Region', got.Owner_Distribution__c,
            'AC1: the reason says the postal rule resolved it');
    }

    // ======================================================================
    // AC1 · the Benelux country map sends a Netherlands lead to the Benelux rep even
    //       though its postal code belongs to DACH.
    // ======================================================================
    @isTest
    static void cm02b_benelux_country() {
        setupConfig(3, false);
        List<Lead> leads = new List<Lead>();
        Lead l = mkLead('Netherlands', PREFIX_DACH + '100');
        l.Company = tag + ' cm02b';
        leads.add(l);
        insertLeads(leads);
        Lead got = readBack()[0];
        System.assertEquals(REGION_BENELUX, got.Owner_Region__c,
            'AC1: NL resolved to Benelux against a DACH postal code');
        System.assertEquals('Country', got.Owner_Distribution__c,
            'AC1: the country rule resolved it');
    }

    // ======================================================================
    // AC1 · a country claimed by TWO regions is a config error: the region
    //       comes back marked '?!' (countable, never silently wrong) and the
    //       lead goes to the queue - it is never lost and never guessed.
    // ======================================================================
    @isTest
    static void cm03_country_collision_is_countable() {
        setupConfig(3, true);
        List<Lead> leads = new List<Lead>();
        Lead l = mkLead('Germany', null);
        l.Company = tag + ' cm03';
        leads.add(l);
        insertLeads(leads);
        Lead got = readBack()[0];
        System.assertNotEquals(null, got.Owner_Region__c,
            'AC1: the collision is written, not silent');
        System.assertEquals(true, got.Owner_Region__c.endsWith('?!'),
            'AC1: the region carries the collision marker');
        System.assertEquals(fallbackQueueId(), got.OwnerId,
            'AC1: the queue holds the lead - never lost, never guessed');
        System.assertEquals('Region_Ohne_Eligible', got.Owner_Distribution__c,
            'AC1: the reason makes the state countable in the report');
    }

    // ======================================================================
    // AC1 / R-1 · the NAME-shaped country map: Lead.Country holds country
    //       NAMES in the measured data (Test-Org GROUP BY 2026-12-16:
    //       USA, France, Japan, ...) - not ISO-2 codes. This fixture uses
    //       the shape sales ops will actually maintain: Countries__c
    //       'France' against a lead with Country='France', and proves the
    //       country rule beats a DACH postal prefix on that shape.
    // ======================================================================
    @isTest
    static void cm05_name_shaped_country_match() {
        setupConfig(3, false);
        // Name-shaped claim in its own region (business DML inside runAs).
        System.runAs(reps[0]) {
            SalesRegionAssignment__c fr = new SalesRegionAssignment__c(
                Region_Name__c = REGION_FR,
                Postal_Areas__c = PREFIX_FR,
                Countries__c = 'France'
            );
            insert fr;
            DiscountApprovalManager__c frRow = new DiscountApprovalManager__c();
            frRow.Rep__c = reps[1].Id;
            frRow.Region__c = fr.Id;
            frRow.Rotation_Seq__c = 1;
            insert frRow;
        }
        List<Lead> leads = new List<Lead>();
        Lead l = mkLead('France', PREFIX_DACH + '100');
        l.Company = tag + ' cm05';
        leads.add(l);
        insertLeads(leads);
        Lead got = readBack()[0];
        System.assertEquals(REGION_FR, got.Owner_Region__c,
            'R-1: the name-shaped country map resolved the lead');
        System.assertEquals('Country', got.Owner_Distribution__c,
            'R-1: the country rule fired on the measured data shape');
        System.assertEquals(reps[1].Id, got.OwnerId,
            'R-1: the FR region colleague holds the lead');
    }

    // ======================================================================
    // AC2 · fairness: 3 reps / 9 leads = 3 each in run one, and a second run
    //       of 9 keeps the difference inside the region at 0 (bound: <= 1).
    //       Real bulk: ONE insert statement of 9 records (M15).
    // ======================================================================
    @isTest
    static void cm04_nine_leads_three_each_two_runs() {
        setupConfig(3, false);
        Map<Id, Integer> perRepRun1 = new Map<Id, Integer>();
        List<Lead> run1 = new List<Lead>();
        for (Integer i = 0; i < 9; i++) {
            Lead l = mkLead('Germany', null);
            l.Company = tag + ' cm04-r1-' + i;
            run1.add(l);
        }
        insertLeads(run1);
        tally(readBack(), perRepRun1, 9);
        assertThreeEach(perRepRun1, 'run 1');

        // Run two: the same nine again. The tally carries the first run's
        // counts (openCounts), so the rotation deals 3/3/3 again and the
        // difference inside the region stays 0 (bound: never > 1).
        List<Lead> run2 = new List<Lead>();
        for (Integer i = 0; i < 9; i++) {
            Lead l = mkLead('Germany', null);
            l.Company = tag + ' cm04-r2-' + i;
            run2.add(l);
        }
        insertLeads(run2);
        Map<Id, Integer> perRepRun2 = new Map<Id, Integer>();
        tally(readBack(), perRepRun2, 18);
        assertThreeEachDelta(perRepRun1, perRepRun2, 'runs 1+2');
    }

    private static void tally(List<Lead> leads, Map<Id, Integer> perRep,
                              Integer expectedSize) {
        System.assertEquals(expectedSize, leads.size(),
            'fixture: the expected lead count');
        for (Lead l : leads) {
            Integer held = perRep.containsKey(l.OwnerId)
                ? perRep.get(l.OwnerId) : 0;
            perRep.put(l.OwnerId, held + 1);
        }
    }

    private static void assertThreeEach(Map<Id, Integer> perRep,
                                        String whenLabel) {
        System.assertEquals(3, perRep.size(),
            'AC2 ' + whenLabel + ': all three colleagues hold leads');
        for (Id uid : perRep.keySet()) {
            System.assertEquals(3, perRep.get(uid),
                'AC2 ' + whenLabel + ': exactly three each (3 reps / 9 leads)');
        }
    }

    private static void assertThreeEachDelta(Map<Id, Integer> run1,
                                             Map<Id, Integer> both,
                                             String whenLabel) {
        // Over both runs every colleague must hold 6 (9+9 over 3), so the
        // difference inside the region is 0 - the AC2 bound is <= 1.
        System.assertEquals(3, both.size(),
            'AC2 ' + whenLabel + ': all three colleagues hold leads');
        Integer min = null;
        Integer max = null;
        for (Id uid : both.keySet()) {
            Integer c = both.get(uid);
            if (min == null || c < min) { min = c; }
            if (max == null || c > max) { max = c; }
        }
        System.assertEquals(6, min,
            'AC2 ' + whenLabel + ': 18 leads over 3 colleagues = 6 each');
        System.assertEquals(true, max - min <= 1,
            'AC2 ' + whenLabel
                + ': the difference inside the region never exceeds 1');
    }
}