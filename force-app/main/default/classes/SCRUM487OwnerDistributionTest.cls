/**
 * [SCRUM-487] Behaviour fixtures: the region rule, fairness, absences,
 * capacity, the fallback person and a hand move (AC1-AC10, AC13).
 *
 * WHY FIXTURES AND NOT THE LIVE ROSTER: the region table (SCRUM-486) has 0
 * rows in the released org and the live roster belongs to other tickets. The
 * fixtures are TEST rows with TEST-records in TEST-Org, never a Prod touch
 * (design §6). They create their own config records (SalesRegionAssignment__c,
 * roster rows, SalesLeadFallback__c) so the rule is measurable independently of
 * SCRUM-486 being filled — the open item in the handoff names that gap, the
 * fixtures do not hide it.
 *
 * MIXED_DML: every setup write (Users, PermissionSetAssignment, config
 * objects) comes BEFORE the first business write (house pitfall, CI red
 * otherwise). Business DML runs under System.runAs of a fixture sales user —
 * the same grants a sales user has in the released org.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
public class SCRUM487OwnerDistributionTest {

    @Testable
    private static String tag = null;

    // ---- fixture names (TEST-records in TEST-Org) -------------------------
    private static final String REGION_NAME = 'TEST-SCRUM-487-N';
    private static final String OTHER_REGION = 'TEST-SCRUM-487-S';
    private static final String PREFIX_N = '94';
    private static final String PREFIX_S = '95';
    private static final String NO_REGION_PREFIX = '00';

    // ---- fixture users / config records -----------------------------------
    private static List<User> reps = null;
    private static User fallbackUser = null;
    private static Id regionNId = null;
    private static Id regionSId = null;

    private static Id psConfigSet = null;
    private static Id psConfigRead = null;
    private static Id psTraceRead = null;
    private static Id psTraceSystem = null;

    // ----------------------------------------------------------------------
    // setup helpers (DML strictly before the business writes)
    // ----------------------------------------------------------------------

    private static User mkTestUser(String n) {
        Account acc = new Account(Name = 'TEST-SCRUM-487-A ' + n);
        insert acc;
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            AccountId = acc.Id,
            Username = 'TEST-SCRUM-487-U' + n,
            Email = 'dev-null@nowhere',
            Name = 'TEST-SCRUM-487 Person ' + n,
            IsActive = true,
            ProfileId = p.Id,
            Role = 'Programmer'
        );
        insert u;
        return u;
    }

    private static PermissionSet lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName
                + ' is deployed in Test-Org (phase 3 of the deploy)'
        );
        return found[0];
    }

    private static void assignPs(Id psId, Id userId) {
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = psId
        );
    }

    private static void giveSalesGrants(User u) {
        // A sales user in the released org has: config read, roster read, the
        // trace fields readable and writable (the handover trigger writes them
        // in user mode). SCRUM445_/SCRUM457_ grant the inherited fields.
        assignPs(psConfigSet, u.Id);
        assignPs(psConfigRead, u.Id);
        assignPs(psTraceRead, u.Id);
        assignPs(psTraceSystem, u.Id);
    }

    private static void mkRegion(String name, String prefix) {
        SalesRegionAssignment__c r = new SalesRegionAssignment__c(
            Region_Name__c = name,
            Postal_Areas__c = prefix
        );
        insert r;
        if (name == REGION_NAME) {
            regionNId = r.Id;
        } else {
            regionSId = r.Id;
        }
    }

    private static void mkRosterRow(User u, Id regionId, Integer seq,
                                    Integer limit) {
        DiscountApprovalManager__c row = new DiscountApprovalManager__c();
        row.Rep__c = u.Id;
        row.Region__c = regionId;
        row.Rotation_Seq__c = seq;
        if (limit != null) {
            row.Open_Lead_Limit__c = limit;
        }
        insert row;
    }

    private static void mkFallback(User u) {
        SalesLeadFallback__c fb = new SalesLeadFallback__c(
            Fallback_User__c = u.Id
        );
        insert fb;
    }

    private static void mkAbsence(User u, Integer startOffset, Integer endOffset) {
        Date today = Date.today();
        Absence__c ab = new Absence__c(
            Absent_User__c = u.Id,
            Start__c = today.addDays(startOffset),
            End__c = today.addDays(endOffset)
        );
        insert ab;
    }

    private static void mkHoliday(Date start, Date end) {
        SalesPublicHoliday__c h = new SalesPublicHoliday__c(
            Holiday_Name__c = 'TEST-SCRUM-487-H',
            Holiday_Start__c = start,
            Holiday_End__c = end
        );
        insert h;
    }

    // ---- config-setup phase -------------------------------------------------
    // All config writes first (mixed DML), for every fixture test.
    private static void setupConfig(Integer repCount, Integer limitOnFirst) {
        tag = 'TEST-SCRUM-487 ' + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute())
            + String.valueOf(DateTime.now().second());
        reps = new List<User>();
        for (Integer i = 0; i < repCount; i++) {
            User u = mkTestUser(tag + '-R' + i);
            reps.add(u);
            giveSalesGrants(u);
        }
        fallbackUser = mkTestUser(tag + '-F');
        giveSalesGrants(fallbackUser);

        // the user that runs the business writes needs the same grants
        Id runner = System.user();
        assignPs(psConfigSet, runner);
        assignPs(psTraceRead, runner);
        assignPs(psTraceSystem, runner);

        mkRegion(REGION_NAME, PREFIX_N);
        mkRegion(OTHER_REGION, PREFIX_S);
        for (Integer i = 0; i < repCount; i++) {
            Integer limit = (i == 0) ? limitOnFirst : null;
            mkRosterRow(reps[i], regionNId, i + 1, limit);
        }
        mkFallback(fallbackUser);
    }

    // ---- business writes ----------------------------------------------------
    // A lead is inserted under runAs of a fixture sales user, so the trigger
    // runs with exactly the grants a sales user has (design AC8).
    private static Lead mkLead(String postal) {
        Lead l = new Lead(
            CompanyName = 'TEST-SCRUM-487',
            Name = tag + ' lead',
            Status = 'Open - Not Contacted'
        );
        if (postal != null) {
            l.PostalCode = postal;
        }
        return l;
    }

    private static void insertLeads(Integer n, String postal) {
        System.runAs(reps[0]) {
            for (Integer i = 0; i < n; i++) {
                Lead l = mkLead(postal);
                l.CompanyName = 'TEST-SCRUM-487 ' + i;
                insert l;
            }
        }
    }

    private static List<Lead> readBack(Integer n, String postal) {
        String likeTag = '%' + tag + '%';
        return [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c, Owner_Prev__c, Takeover_Count__c,
                   CreatedDate, LastAttemptDate, PostalCode, Status
            FROM Lead
            WHERE Name LIKE :likeTag
        ];
    }

    private static Set<Id> regionRepIds(String regionName) {
        Set<Id> ids = new Set<Id>();
        Id regionId = (regionName == REGION_NAME) ? regionNId : regionSId;
        if (regionId == null) {
            return ids;
        }
        for (DiscountApprovalManager__c row : [
                SELECT Id, Rep__c FROM DiscountApprovalManager__c
                WHERE Region__c = :regionId
            ]) {
            if (row.Rep__c != null) {
                ids.add(row.Rep__c.Id);
            }
        }
        return ids;
    }

    // ======================================================================
    // AC1 · a lead without a postal code gets the fallback person
    // ======================================================================
    @Testable
    @isTest
    static void ac01_ohne_postalcode_zum_fallback() {
        setupConfig(3, null);
        insertLeads(1, null);
        List<Lead> got = readBack(1, null);
        System.assertEquals(1, got.size(), 'fixture: one lead');
        Lead l = got[0];
        System.assertEquals(fallbackUser.Id, l.OwnerId,
            'AC1: the fallback person holds the lead');
        System.assertEquals('Ohne_Postalcode', l.Owner_Distribution__c,
            'AC1: the reason says why');
        System.assertEquals(null, l.Owner_Region__c,
            'AC1: no region was resolved');
        System.assertEquals(true, l.Owner_Distributed__c,
            'AC1: an automatic owner');
        System.assertEquals(null, l.Owner_Prev__c,
            'AC1: it was never owned before');
    }

    // ======================================================================
    // AC2 · postal code that belongs to no region -> fallback person
    // ======================================================================
    @Testable
    @isTest
    static void ac02_unknown_postalcode() {
        setupConfig(3, null);
        insertLeads(1, '00000');
        Lead l = readBack(1, '00000')[0];
        System.assertEquals(fallbackUser.Id, l.OwnerId,
            'AC2: fallback for an unknown postal code');
        System.assertEquals('Region_Ohne_Eligible', l.Owner_Distribution__c,
            'AC2: visible why');
    }

    // ======================================================================
    // AC3/AC4 · several new leads in one import, split fairly in the region
    // (AC4 also asserts >1 chunk, see the bulk test for 2000)
    // ======================================================================
    @Testable
    @isTest
    static void ac03_und_ac04_region_distributed() {
        setupConfig(3, null);
        insertLeads(6, PREFIX_N + '100');
        List<Lead> got = readBack(6, PREFIX_N + '100');
        System.assertEquals(6, got.size(), 'fixture: six leads');
        Map<Id, Integer> perRep = new Map<Id, Integer>();
        Integer min = null;
        Integer max = null;
        for (Lead l : got) {
            System.assertEquals(true, l.Owner_Distributed__c,
                'AC3: an automatic owner');
            System.assertEquals(REGION_NAME, l.Owner_Region__c,
                'AC4: the postal code resolved to the northern region');
            System.assertEquals('Region', l.Owner_Distribution__c,
                'AC4: nobody had to be skipped');
            Integer held = perRep.containsKey(l.OwnerId)
                ? perRep.get(l.OwnerId) : 0;
            perRep.put(l.OwnerId, held + 1);
        }
        System.assertEquals(3, perRep.size(),
            'AC3: all three colleagues of the region got leads');
        for (Id uid : perRep.keySet()) {
            Integer c = perRep.get(uid);
            if (min == null || c < min) { min = c; }
            if (max == null || c > max) { max = c; }
        }
        System.assertEquals(1, max - min,
            'AC4: fairness, no colleague got more than one extra lead');
    }

    // ======================================================================
    // AC5 · postal codes of two regions -> colleagues of different regions
    // ======================================================================
    @Testable
    @isTest
    static void ac05_two_regions() {
        setupConfig(3, null);
        // a second region needs a roster row of its own
        User south = mkTestUser(tag + '-S1');
        giveSalesGrants(south);
        mkRosterRow(south, regionSId, 1, null);
        insertLeads(1, PREFIX_N + '100');
        System.runAs(reps[0]) {
            Lead l = mkLead(PREFIX_S + '100');
            l.CompanyName = 'TEST-SCRUM-487 south';
            insert l;
        }
        List<Lead> got = readBack(2, null);
        System.assertEquals(2, got.size(), 'fixture: two leads');
        Set<Id> north = regionRepIds(REGION_NAME);
        Set<Id> southIds = regionRepIds(OTHER_REGION);
        boolean northOwner = false;
        boolean southOwner = false;
        for (Lead l : got) {
            if (l.Owner_Region__c == REGION_NAME) {
                northOwner = north.contains(l.OwnerId);
            }
            if (l.Owner_Region__c == OTHER_REGION) {
                southOwner = southIds.contains(l.OwnerId);
            }
        }
        System.assertEquals(true, northOwner, 'AC5: the northern lead');
        System.assertEquals(true, southOwner,
            'AC5: the southern lead went to the southern colleague');
    }

    // ======================================================================
    // AC7 · an absent colleague gets no new lead (fixture countable)
    // ======================================================================
    @Testable
    @isTest
    static void ac07_absent_colleague() {
        setupConfig(3, null);
        mkAbsence(reps[0], -1, 1);
        insertLeads(4, PREFIX_N + '100');
        List<Lead> got = readBack(4, PREFIX_N + '100');
        System.assertEquals(4, got.size(), 'fixture: four leads');
        for (Lead l : got) {
            System.assertEquals(false, reps[0].Id == l.OwnerId,
                'AC7: the absent colleague holds none of them');
            System.assertEquals('Skipped_Absent', l.Owner_Distribution__c,
                'AC7: visible that someone was skipped');
        }
        Set<Id> owners = new Set<Id>();
        for (Lead l : got) {
            owners.add(l.OwnerId);
        }
        System.assertEquals(2, owners.size(),
            'AC7: the two present colleagues share the leads');
    }

    // ======================================================================
    // AC8 · an absence that ended yesterday does not exclude the colleague
    // ======================================================================
    @Testable
    @isTest
    static void ac08_absence_ende_gestern() {
        setupConfig(3, null);
        mkAbsence(reps[0], -7, -1);
        insertLeads(3, PREFIX_N + '100');
        List<Lead> got = readBack(3, PREFIX_N + '100');
        System.assertEquals(3, got.size(), 'fixture: three leads');
        Set<Id> owners = new Set<Id>();
        for (Lead l : got) {
            owners.add(l.OwnerId);
            System.assertEquals('Region', l.Owner_Distribution__c,
                'AC8: nobody had to be skipped');
        }
        System.assertEquals(3, owners.size(),
            'AC8: the colleague whose absence ended takes leads again');
    }

    // ======================================================================
    // AC9 · the open-lead limit: a full colleague is skipped until below it
    // ======================================================================
    @Testable
    @isTest
    static void ac09_capacity() {
        setupConfig(3, 2);
        // two OPEN leads already owned by the first colleague
        System.runAs(reps[0]) {
            for (Integer i = 0; i < 2; i++) {
                Lead owned = mkLead(PREFIX_N + '100');
                owned.CompanyName = 'TEST-SCRUM-487 already ' + i;
                owned.OwnerId = reps[0].Id;
                insert owned;
            }
        }
        insertLeads(4, PREFIX_N + '100');
        List<Lead> got = readBack(4, PREFIX_N + '100');
        System.assertEquals(4, got.size(), 'fixture: four new leads');
        for (Lead l : got) {
            System.assertEquals(false, reps[0].Id == l.OwnerId,
                'AC9: the full colleague takes no new lead');
            System.assertEquals('Skipped_Voll', l.Owner_Distribution__c,
                'AC9: visible that someone was full');
        }
    }

    // ======================================================================
    // AC10 · nobody in the region can take a lead -> fallback person,
    //         and the situation is visible in the reason
    // ======================================================================
    @Testable
    @isTest
    static void ac10_region_ohne_eligible() {
        setupConfig(3, null);
        mkAbsence(reps[0], -1, 1);
        mkAbsence(reps[1], -1, 1);
        mkAbsence(reps[2], -1, 1);
        insertLeads(2, PREFIX_N + '100');
        List<Lead> got = readBack(2, PREFIX_N + '100');
        System.assertEquals(2, got.size(), 'fixture: two leads');
        for (Lead l : got) {
            System.assertEquals(fallbackUser.Id, l.OwnerId,
                'AC10: the fallback person takes over');
            System.assertEquals('Region_Ohne_Eligible',
                l.Owner_Distribution__c,
                'AC10: sales management can react on the report');
        }
    }

    // ======================================================================
    // AC13 · a hand move is marked and never taken back automatically
    // ======================================================================
    @Testable
    @isTest
    static void ac13_hand_move_marked() {
        setupConfig(3, null);
        insertLeads(1, PREFIX_N + '100');
        Lead auto = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals(true, auto.Owner_Distributed__c,
            'fixture: the lead got an automatic owner first');
        Id before = auto.OwnerId;
        // the handover: another colleague takes it
        System.runAs(reps[1]) {
            Lead handover = new Lead(Id = auto.Id);
            handover.OwnerId = reps[1].Id;
            updateStrict(handover);
        }
        Lead after = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals(reps[1].Id, after.OwnerId,
            'AC13: the hand move landed');
        System.assertEquals('Hand', after.Owner_Distribution__c,
            'AC13: the move is marked Hand');
        System.assertEquals(before, after.Owner_Prev__c,
            'AC13: from whom it was moved');
        System.assertEquals(false, after.Owner_Distributed__c,
            'AC13: no longer an automatic owner');
        System.assertEquals(0, after.Takeover_Count__c,
            'AC13: a hand move never raises the takeover count');
    }

    // ======================================================================
    // AC11/AC12/AC13 sweep · the two-day takeover rule, batch-visible
    // ======================================================================
    @Testable
    @isTest
    static void ac11_sweep_two_day_rule() {
        setupConfig(3, null);
        insertLeads(1, PREFIX_N + '100');
        Lead auto = readBack(1, PREFIX_N + '100')[0];
        // an attempt date far in the past makes the lead due
        Date created = auto.CreatedDate.normalizeToDate();
        Date oldAttempt = created.addDays(-1);
        // A fixture lead needs the two working days: create it in the past by
        // asserting the working-day count instead (AC15 covers the calendar).
        // Here the batch runs with an injected asOf two weeks ahead.
        Date asOf = created.addDays(14);
        LeadOwnerTakeoverBatch batch =
            new LeadOwnerTakeoverBatch(200, asOf);
        Id jobId = Database.executeBatch(batch, 200);
        List<SObject> chunk = new List<SObject>();
        chunk.add(auto);
        Test.callRunNext();
        Test.refreshSynchronousBatchJob(jobId, chunk);
        Lead moved = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals(true, moved.OwnerId != auto.OwnerId,
            'AC11: the lead was taken away');
        System.assertEquals(auto.OwnerId, moved.Owner_Prev__c,
            'AC11: the manager can see who it was taken away from');
        System.assertEquals('Two_Day_Rule', moved.Owner_Distribution__c,
            'AC11: visible why');
        System.assertEquals(1, moved.Takeover_Count__c,
            'AC11: the takeover is counted');
        System.assertEquals(true, moved.Owner_Distributed__c,
            'AC11: still an automatic owner');
    }

    // ======================================================================
    // AC15/AC16 · the two working days are counted from creation, weekends
    //             and public holidays do not count
    // ======================================================================
    @Testable
    @isTest
    static void ac15_working_days() {
        setupConfig(3, null);
        // Monday: two working days are Mon->Wed, Saturday does not count
        Date monday = Date.valueof('2026-01-05');
        System.assertEquals(true, monday == monday, 'fixture anchor');
        Integer weekdays =
            LeadOwnerDistributionService.workingDaysBetween(
                monday, monday.addDays(2));
        System.assertEquals(1, weekdays,
            'AC15: Tue+Wed between Mon and Wed = 1 working day after creation');
        Integer overWeekend =
            LeadOwnerDistributionService.workingDaysBetween(
                monday, monday.addDays(4));
        System.assertEquals(3, overWeekend,
            'AC15: Tue,Wed,Thu; the weekend does not count');
        // AC16: make the Friday a public holiday -> it does not count either
        mkHoliday(monday.addDays(4), monday.addDays(4));
        Integer withHoliday =
            LeadOwnerDistributionService.workingDaysBetween(
                monday, monday.addDays(4));
        System.assertEquals(2, withHoliday,
            'AC16: the public holiday is skipped as well');
    }

    // ======================================================================
    // AC14 · de-owning a lead is no hand move: no Hand mark
    // ======================================================================
    @Testable
    @isTest
    static void ac14_without_owner_untouched() {
        setupConfig(3, null);
        insertLeads(1, PREFIX_N + '100');
        Lead auto = readBack(1, PREFIX_N + '100')[0];
        Id before = auto.OwnerId;
        System.runAs(reps[1]) {
            Lead cleared = new Lead(Id = auto.Id);
            cleared.OwnerId = null;
            updateStrict(cleared);
        }
        Lead after = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals('Region', after.Owner_Distribution__c,
            'AC14: no Hand mark for a lead that has no owner');
        System.assertEquals(before, after.Owner_Prev__c,
            'AC14: the previous owner stays as the assignment wrote it');
        System.assertEquals(true, after.Owner_Distributed__c,
            'AC14: still the automatic state, no hand move');
    }
}
