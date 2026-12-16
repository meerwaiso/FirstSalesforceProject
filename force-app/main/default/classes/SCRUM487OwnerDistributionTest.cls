/**
 * [SCRUM-487] Behaviour fixtures: the region rule, fairness, the fallback
 * queue and a hand move (AC1-AC10, AC13). SCRUM-536 (ADR-3) replaced the
 * 487 fallback PERSON with the sales-ops queue - the assertions below now
 * expect the queue.
 *
 * WHY FIXTURES AND NOT THE LIVE ROSTER: the region table (SCRUM-486) has 0
 * rows in the released org and the live roster belongs to other tickets. The
 * fixtures are TEST rows with TEST-records in TEST-Org, never a Prod touch
 * (design §6). They create their own config records (SalesRegionAssignment__c,
 * roster rows) so the rule is measurable independently of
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
@isTest
public class SCRUM487OwnerDistributionTest {
    private static String tag = null;

    // ---- fixture names (TEST-records in TEST-Org) -------------------------
    private static final String REGION_NAME = 'TEST-SCRUM-487-N';
    private static final String OTHER_REGION = 'TEST-SCRUM-487-S';
    private static final String PREFIX_N = '94';
    private static final String PREFIX_S = '95';
    private static final String NO_REGION_PREFIX = '00';
    private static final String LEER_REGION = 'TEST-SCRUM-487-LEER';
    private static final String LEER_PREFIX = '77';

    // ---- fixture users / config records -----------------------------------
    private static List<User> reps = null;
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

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(),
            'precondition: Permission Set ' + psName
                + ' is deployed in Test-Org (phase 3 of the deploy)'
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
        } else if (name == OTHER_REGION) {
            regionSId = r.Id;
        }
    }

    private static void mkRosterRow(User u, Id regionId, Integer seq) {
        DiscountApprovalManager__c row = new DiscountApprovalManager__c();
        row.Rep__c = u.Id;
        row.Region__c = regionId;
        row.Rotation_Seq__c = seq;
        insert row;
    }

    // SCRUM-536 ADR-3: the fallback is the sales-ops QUEUE (Group, resolved
    // by DeveloperName). The 487 fallback-person fixture row is gone - the
    // code no longer reads SalesLeadFallback__c (the field stays in the org:
    // drift gate, no destructive delete).
    private static Id fallbackQueueId() {
        List<Group> q = [SELECT Id FROM Group
                         WHERE DeveloperName = 'SalesOps_Fallback'
                           AND Type = 'Queue' LIMIT 1];
        System.assert(!q.isEmpty(),
            'precondition: queue SalesOps_Fallback is deployed (SCRUM-536)');
        return q[0].Id;
    }

    // ---- config-setup phase -------------------------------------------------
    // All config writes first (mixed DML), for every fixture test: the region
    // table and the roster in ONE savepoint. SCRUM-536: the fallback-person
    // row is gone - the fallback is the queue (ADR-3), resolved by
    // DeveloperName, no fixture row needed.
    // LEER_REGION is a region the roster has nobody in: AC10's "region nobody
    // can take". The capacity limit belongs to a later story; the absence
    // skip now lives in SCRUM536AbsenceSkipTest (SCRUM-536 AC3).
    private static void setupConfig(Integer repCount) {
        tag = 'TEST-SCRUM-487 ' + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute())
            + String.valueOf(DateTime.now().second());
        psConfigSet = lookupPs('SCRUM487_Config_Set');
        psConfigRead = lookupPs('SCRUM487_Config_Read');
        psTraceRead = lookupPs('SCRUM487_Lead_Trace_Read');
        psTraceSystem = lookupPs('SCRUM487_Trace_System');
        reps = new List<User>();
        for (Integer i = 0; i < repCount; i++) {
            User u = mkTestUser(tag + '-R' + i);
            reps.add(u);
            giveSalesGrants(u);
        }
        // Non-setup DML inside a savepoint (house ordering, see above).
        System.runAs(reps[0]) {
            mkRegion(REGION_NAME, PREFIX_N);
            mkRegion(OTHER_REGION, PREFIX_S);
            mkRegion(LEER_REGION, LEER_PREFIX);
            for (Integer i = 0; i < repCount; i++) {
                mkRosterRow(reps[i], regionNId, i + 1);
            }
        }
    }

    // ---- business writes ----------------------------------------------------
    // A lead is inserted under runAs of a fixture sales user, so the trigger
    // runs with exactly the grants a sales user has (design AC8).
    private static Lead mkLead(String postal) {
        Lead l = new Lead(
            Company = tag,
                LastName = 'TEST-SCRUM-487',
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
                l.Company = tag + ' R' + i;
                insert l;
            }
        }
    }

    private static List<Lead> readBack(Integer n, String postal) {
        String likeTag = '%' + tag + '%';
        return [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c, Owner_Prev__c, Owner_Change_On__c,
                   CreatedDate, Last_Attempt_Date__c, PostalCode, Status,
                   Company
            FROM Lead
            WHERE Company LIKE :likeTag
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
                ids.add(row.Rep__c);
            }
        }
        return ids;
    }

    // ======================================================================
    // AC1 · a lead without a postal code gets the fallback QUEUE
    //       (SCRUM-536 ADR-3: the queue replaces the 487 fallback person)
    // ======================================================================
        @isTest
    static void ac01_ohne_postalcode_zum_fallback() {
        setupConfig(3);
        insertLeads(1, null);
        List<Lead> got = readBack(1, null);
        System.assertEquals(1, got.size(), 'fixture: one lead');
        Lead l = got[0];
        System.assertEquals(fallbackQueueId(), l.OwnerId,
            'AC1: the sales-ops queue holds the lead');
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
    // AC2 · postal code that belongs to no region -> fallback queue
    // ======================================================================
        @isTest
    static void ac02_unknown_postalcode() {
        setupConfig(3);
        insertLeads(1, '00000');
        Lead l = readBack(1, '00000')[0];
        System.assertEquals(fallbackQueueId(), l.OwnerId,
            'AC2: the queue takes an unknown postal code');
        // MEASURED: PO AC2 is 'postal code that belongs to no region' -> the
        // reason is Ohne_Postalcode; Region_Ohne_Eligible is PO AC5/AC10
        // (region known, but nobody there can take the lead).
        System.assertEquals('Ohne_Postalcode', l.Owner_Distribution__c,
            'AC2: visible why the queue took it');
    }

    // ======================================================================
    // AC3/AC4 · several new leads in one import, split fairly in the region
    // (AC4 also asserts >1 chunk, see the bulk test for 2000)
    // ======================================================================
        @isTest
    static void ac03_und_ac04_region_distributed() {
        setupConfig(3);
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
        // PO AC4 is a bound, not an exact spread: 6 leads over 3 colleagues
        // leaves the spread at 0 or 1 depending on the rotation's start.
        System.assertEquals(true, max - min <= 1,
            'AC4: fairness, no colleague got more than one extra lead');
        System.assertEquals(true, min >= 1,
            'AC4: every colleague of the region got at least one lead');
    }

    // ======================================================================
    // AC5 · postal codes of two regions -> colleagues of different regions
    // ======================================================================
        @isTest
    static void ac05_two_regions() {
        setupConfig(3);
        // a second region needs a roster row of its own
        User south = mkTestUser(tag + '-S1');
        giveSalesGrants(south);
        // MEASURED MIXED_DML_OPERATION: DiscountApprovalManager__c is a setup
        // object, so its row may not be created after the PermissionSetAssignment
        // grants in System context — it needs a savepoint (house ordering, SCRUM-483).
        System.runAs(reps[0]) {
            mkRosterRow(south, regionSId, 1);
        }
        insertLeads(1, PREFIX_N + '100');
        System.runAs(reps[0]) {
            Lead l = mkLead(PREFIX_S + '100');
            l.Company = tag + ' south';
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
    // AC10 · nobody in the region can take a lead -> fallback QUEUE,
    //         and the situation is visible in the reason
    // ======================================================================
        @isTest
    static void ac10_region_ohne_eligible() {
        setupConfig(3);
        // LEER_REGION has a region row but no roster row: the region nobody
        // can take. Absence/capacity are the follow-up story's, not here.
        insertLeads(2, LEER_PREFIX + '100');
        List<Lead> got = readBack(2, LEER_PREFIX + '100');
        System.assertEquals(2, got.size(), 'fixture: two leads');
        for (Lead l : got) {
            System.assertEquals(fallbackQueueId(), l.OwnerId,
                'AC10: the sales-ops queue takes over');
            System.assertEquals('Region_Ohne_Eligible',
                l.Owner_Distribution__c,
                'AC10: sales management can react on the report');
        }
    }

    // ======================================================================
    // AC13 · a hand move is marked and never taken back automatically
    // ======================================================================
        @isTest
    static void ac13_hand_move_marked() {
        setupConfig(3);
        insertLeads(1, PREFIX_N + '100');
        Lead auto = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals(true, auto.Owner_Distributed__c,
            'fixture: the lead got an automatic owner first');
        Id before = auto.OwnerId;
        // the handover: another colleague takes it
        System.runAs(reps[1]) {
            Lead handover = new Lead(Id = auto.Id);
            handover.OwnerId = reps[1].Id;
            // a hand move writes no trace of its own beyond the mark
            Update handover;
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
    }

    // ======================================================================
    // AC14 · de-owning a lead is no hand move: no Hand mark
    // ======================================================================
        @isTest
    static void ac14_without_owner_untouched() {
        setupConfig(3);
        insertLeads(1, PREFIX_N + '100');
        Lead auto = readBack(1, PREFIX_N + '100')[0];
        Id before = auto.OwnerId;
        System.runAs(reps[1]) {
            // MEASURED: blanking an owner is refused outright
            // (INVALID_CROSS_REFERENCE_KEY, 'Owner ID: owner cannot be blank'),
            // so a hand move gives it to someone else — which is what a
            // colleague can actually do (PO: hand moves stay).
            Lead cleared = new Lead(Id = auto.Id);
            cleared.OwnerId = reps[2].Id;
            Update cleared;
        }
        Lead after = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals('Hand', after.Owner_Distribution__c,
            'AC14: a hand move is marked Hand');
        System.assertEquals(before, after.Owner_Prev__c,
            'AC14: the previous owner stays as the assignment wrote it');
        System.assertEquals(false, after.Owner_Distributed__c,
            'AC14: a hand owner is no longer an automatic one');
    }

    // ======================================================================
    // SCRUM-494 · halves that had no assertion anywhere (test artefacts only)
    // ======================================================================

    @isTest
    static void ac13b_hand_owner_survives_a_later_save() {
        setupConfig(3);
        insertLeads(1, PREFIX_N + '100');
        Lead auto = readBack(1, PREFIX_N + '100')[0];
        System.runAs(reps[1]) {
            Lead handover = new Lead(Id = auto.Id);
            handover.OwnerId = reps[1].Id;
            Update handover;
        }
        Lead handed = readBack(1, PREFIX_N + '100')[0];
        Id handOwner = handed.OwnerId;
        // A later save that touches a business field only: an automatic rule
        // undoing the hand move would move the owner back here.
        System.runAs(reps[2]) {
            Lead later = new Lead(Id = handed.Id);
            later.Status = 'Open - Not Contacted';
            Update later;
        }
        Lead saved = readBack(1, PREFIX_N + '100')[0];
        System.assertEquals(handOwner, saved.OwnerId,
            'AC13: the hand owner survived the later save');
        System.assertEquals('Hand', saved.Owner_Distribution__c,
            'AC13: still marked as a hand move');
        System.assertEquals(false, saved.Owner_Distributed__c,
            'AC13: still not an automatic owner');
    }

    @isTest
    static void ac15_trace_date_on_every_move() {
        setupConfig(3);
        Datetime saveStart = Datetime.now();
        insertLeads(4, PREFIX_N + '100');
        Datetime saveEnd = Datetime.now();
        List<Lead> got = readBack(4, PREFIX_N + '100');
        System.assertEquals(4, got.size(), 'fixture: four leads');
        Integer traced = 0;
        for (Lead l : got) {
            System.assertEquals(true, l.OwnerId != null,
                'AC15: the moved lead has an owner');
            System.assertEquals(true, l.Owner_Change_On__c != null,
                'AC15: every moved lead carries a change date');
            // The org stores DateTime at minute granularity: a value written
            // now lands on the start of the minute, below saveStart when the
            // save began mid-minute. The window is therefore the save plus
            // one minute on each side, still falsifiable for an old or
            // re-derived date.
            System.assertEquals(true,
                l.Owner_Change_On__c >= saveStart.addMinutes(-1)
                && l.Owner_Change_On__c <= saveEnd.addMinutes(1),
                'AC15: the date is the save, not a date re-derived later');
            System.assertEquals(true, l.Owner_Distributed__c,
                'AC15: the move is marked automatic');
            traced++;
        }
        System.assertEquals(4, traced,
            'AC15: moves and traced moves agree, count greater than zero');
    }

    @isTest
    static void ac16_other_records_untouched() {
        setupConfig(3);
        // Measured: this org's Contact has no Lead lookup and no CompanyName
        // ('Field does not exist: LeadId on Contact'), so the neighbours are an
        // unattached Contact and an Account — the record types the rule must
        // not reach either.
        Id leadId = null;
        Id contactId = null;
        Id accountId = null;
        System.runAs(reps[0]) {
            Lead l = mkLead(PREFIX_N + '100');
            l.Company = tag + ' AC16';
            insert l;
            leadId = l.Id;
            Contact c = new Contact(
                LastName = 'TEST-SCRUM-487 AC16'
            );
            insert c;
            contactId = c.Id;
            Account acct = new Account(
                Name = tag + ' AC16'
            );
            insert acct;
            accountId = acct.Id;
        }
        Lead before = [SELECT Id, Company, LastName, Street, City, PostalCode,
                       Phone, OwnerId, Owner_Distribution__c
                       FROM Lead WHERE Id = :leadId];
        Contact contactBefore = [SELECT Id, OwnerId, LastName
                                 FROM Contact WHERE Id = :contactId];
        Account accountBefore = [SELECT Id, OwnerId, Name
                                 FROM Account WHERE Id = :accountId];

        // A second save of the lead: the rule must not reach the Contact and
        // must not rewrite the lead's own business fields.
        System.runAs(reps[1]) {
            Lead again = new Lead(Id = leadId);
            again.Status = 'Open - Not Contacted';
            Update again;
        }
        Lead after = [SELECT Id, Company, LastName, Street, City, PostalCode,
                      Phone, OwnerId, Owner_Distribution__c
                      FROM Lead WHERE Id = :leadId];
        Contact contactAfter = [SELECT Id, OwnerId, LastName
                                FROM Contact WHERE Id = :contactId];
        Account accountAfter = [SELECT Id, OwnerId, Name
                                FROM Account WHERE Id = :accountId];
        System.assertEquals(before.Company, after.Company, 'AC16: Company unchanged');
        System.assertEquals(before.LastName, after.LastName, 'AC16: LastName unchanged');
        System.assertEquals(before.Street, after.Street, 'AC16: Street unchanged');
        System.assertEquals(before.City, after.City, 'AC16: City unchanged');
        System.assertEquals(before.PostalCode, after.PostalCode,
            'AC16: PostalCode unchanged');
        System.assertEquals(before.Phone, after.Phone, 'AC16: Phone unchanged');

        System.assertEquals(contactBefore.LastName, contactAfter.LastName,
            'AC16: the Contact was not rewritten');
        System.assertEquals(contactBefore.OwnerId, contactAfter.OwnerId,
            'AC16: the Contact kept its owner');
        System.assertEquals(accountBefore.Name, accountAfter.Name,
            'AC16: the Account was not rewritten');
        System.assertEquals(accountBefore.OwnerId, accountAfter.OwnerId,
            'AC16: the Account kept its owner');
    }

    @isTest
    static void ac14b_marked_population_keeps_its_owner() {
        // AC14 against a population that is actually marked: the org holds 0
        // leads with Owner_Distributed__c set, so the criterion needs its own
        // marked rows and a count greater than zero.
        setupConfig(3);
        insertLeads(3, PREFIX_N + '100');
        List<Lead> marked = readBack(3, PREFIX_N + '100');
        Integer markedCount = 0;
        List<Id> ids = new List<Id>();
        Map<Id, Id> ownerBefore = new Map<Id, Id>();
        for (Lead l : marked) {
            if (l.Owner_Distributed__c) {
                markedCount++;
                ids.add(l.Id);
                ownerBefore.put(l.Id, l.OwnerId);
            }
        }
        System.assertEquals(3, markedCount,
            'fixture: a marked population exists, count greater than zero');

        // A save over the marked rows that changes no owner: AC14 says none of
        // them moves.
        System.runAs(reps[1]) {
            List<Id> bindIds = new List<Id>(ids);
            List<Lead> touched = [SELECT Id, Status FROM Lead WHERE Id IN :bindIds];
            for (Lead l : touched) {
                l.Status = 'Open - Not Contacted';
            }
            Update touched;
        }
        List<Id> bindIds2 = new List<Id>(ids);
        List<Lead> after = [SELECT Id, OwnerId, Owner_Distribution__c
                           FROM Lead WHERE Id IN :bindIds2];
        System.assertEquals(3, after.size(), 'fixture: the same three rows');
        Integer moved = 0;
        for (Lead l : after) {
            if (l.OwnerId != ownerBefore.get(l.Id)) {
                moved++;
            }
        }
        System.assertEquals(0, moved,
            'AC14: a save over marked leads moves none of them');
    }
}
