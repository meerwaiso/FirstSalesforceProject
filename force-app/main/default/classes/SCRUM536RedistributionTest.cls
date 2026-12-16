/**
 * [SCRUM-536] AC6 · the redistribution of a deactivated rep's OPEN leads
 * within their region - and what it must NOT touch.
 *
 * Redistribution is a scheduled scan, not a User trigger (house SCRUM-483:
 * deactivation has no trigger hook, and a deactivation must never fail
 * because of the redistribution). The test therefore drives the real entry
 * point - LeadRedistributionScheduler.execute -> Database.executeBatch,
 * synchronous inside Test.startTest/stopTest.
 *
 * TRANSACTION ORDERING (house, measured in SCRUM-483): setup DML (Users,
 * PermissionSetAssignment) strictly first in System context; ALL business DML
 * of the fixture inside one System.runAs savepoint; the deactivation (setup
 * DML) and the batch run together inside startTest - setup DML may not follow
 * business DML in one transaction (MIXED_DML_OPERATION measured), and Apex
 * refuses to create a record for an already inactive owner
 * (INACTIVE_OWNER_OR_USER measured), so the leads are seeded while the rep
 * is STILL active and the switch-off happens before the scan.
 *
 * AC13 carry-over (PO comment 24691, O-1 confirmed): a hand move by an
 * ACTIVE owner is never redistributed - the batch's candidate query only
 * reaches leads owned by an INACTIVE user. A hand move OF the deactivated
 * rep IS redistributed (O-1: AC5 protects active owners, not orphans).
 *
 * @author developer-agent
 * @date 2026-12-16
 */
@isTest
public class SCRUM536RedistributionTest {
    private static String tag = null;

    private static final String REGION_RD = 'TEST-SCRUM-536-RD';
    private static final String PREFIX_RD = '94';

    private static List<User> reps = null;
    private static User departing = null;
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

    // ---- config-setup phase ------------------------------------------------
    // reps[1] is the rep who will be deactivated (NOT reps[0], the seeder:
    // an inserted lead whose OwnerId equals its CreatedById would be
    // auto-distributed by the trigger instead of staying with the fixture
    // owner - measured house behaviour of the 487 insert path).
    // PHASE SPLIT (measured 2026-12-16): setupUsers() is setup DML only and
    // runs first; any Absence__c seeding happens BETWEEN the two phases -
    // an Absence__c trigger-driven save whose transaction already did other
    // custom-object DML dies with tmpVar1 in AbsenceSyncHandler.syncFor (see
    // SCRUM536AbsenceSkipTest.mkAbsence for the full measurement note).
    private static void setupUsers() {
        tag = 'TEST-SCRUM-536-RD-' + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute())
            + String.valueOf(DateTime.now().second());
        psConfigSet = lookupPs('SCRUM487_Config_Set');
        psConfigRead = lookupPs('SCRUM487_Config_Read');
        psTraceRead = lookupPs('SCRUM487_Lead_Trace_Read');
        psTraceSystem = lookupPs('SCRUM487_Trace_System');
        reps = new List<User>();
        for (Integer i = 0; i < 3; i++) {
            User u = mkTestUser(tag + '-R' + i);
            reps.add(u);
            giveSalesGrants(u);
        }
        departing = reps[1];
    }

    private static void setupConfigRows() {
        System.runAs(reps[0]) {
            SalesRegionAssignment__c r = new SalesRegionAssignment__c(
                Region_Name__c = REGION_RD,
                Postal_Areas__c = PREFIX_RD,
                Countries__c = 'DE'
            );
            insert r;
            for (Integer i = 0; i < 3; i++) {
                DiscountApprovalManager__c row = new DiscountApprovalManager__c();
                row.Rep__c = reps[i].Id;
                row.Region__c = r.Id;
                row.Rotation_Seq__c = i + 1;
                insert row;
            }
        }
    }

    // Business DML inside the fixture savepoint. Every lead carries an
    // explicit OwnerId != CreatedById, so the 487 insert path marks it Hand
    // and leaves the owner untouched - exactly the state a deactivated rep
    // leaves behind.
    private static void seedLeads(User owner, Integer openCount,
                                  Integer closedCount) {
        System.runAs(reps[0]) {
            List<Lead> leads = new List<Lead>();
            for (Integer i = 0; i < openCount; i++) {
                leads.add(new Lead(
                    Company = tag + ' rd-open-' + i,
                    LastName = 'TEST-SCRUM-536',
                    Country = 'DE',
                    PostalCode = PREFIX_RD + '100',
                    Status = 'Open - Not Contacted',
                    OwnerId = owner.Id
                ));
            }
            for (Integer i = 0; i < closedCount; i++) {
                leads.add(new Lead(
                    Company = tag + ' rd-closed-' + i,
                    LastName = 'TEST-SCRUM-536',
                    Country = 'DE',
                    PostalCode = PREFIX_RD + '100',
                    // MEASURED Lead status picklist (Test-Org 2026-12-16):
                    // Open - Not Contacted / Working - Contacted /
                    // Closed - Converted / Closed - Not Converted. The closed
                    // fixture uses the second closed value - the batch query
                    // (Status IN open set) never reads it.
                    Status = 'Closed - Not Converted',
                    OwnerId = owner.Id
                ));
            }
            insert leads;
        }
    }

    private static List<Lead> readBack(String companyPart) {
        // SOQL binds a variable, never an expression (measured: "Missing ']'
        // at '+'") - the pattern is concatenated BEFORE the query, house
        // pattern from the 487 readBack.
        String likePattern = '%' + tag + ' ' + companyPart + '%';
        return [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c, Owner_Prev__c, Status
            FROM Lead
            WHERE Company LIKE :likePattern
        ];
    }

    // ---- the run itself: deactivation + scan, house 483 shape -------------
    private static void runRedistribution() {
        Test.startTest();
        // A FRESH sObject, not the cached fixture instance (house SCRUM-459:
        // update rewrites every cached field): the instance still carries
        // Username, and the Trailhead Playground validation rule rejects
        // updates touching it - measured 2026-12-16, validate run
        // 0AfWU00000dznjh0AA: FIELD_CUSTOM_VALIDATION_EXCEPTION "Please do
        // not change usernames in the Trailhead Playground".
        update new User(Id = departing.Id, IsActive = false);
        new LeadRedistributionScheduler().execute(null);
        Test.stopTest();
    }

    // ======================================================================
    // AC6 · the open leads of the deactivated rep are redistributed within
    //       their region (2/2 over the two present colleagues, deterministic
    //       via Rotation_Seq__c); the CLOSED lead is never touched; the
    //       writes carry Reassigned_Deactivation - and NOT the Hand mark
    //       (ADR-4/B4: the redistributionRun flag guards markHandMove).
    // ======================================================================
    @isTest
    static void rd01_open_redistributed_closed_stay() {
        setupUsers();
        setupConfigRows();
        seedLeads(departing, 4, 1);
        runRedistribution();

        List<Lead> open = readBack('rd-open');
        System.assertEquals(4, open.size(), 'fixture: four open leads');
        Map<Id, Integer> perRep = new Map<Id, Integer>();
        for (Lead l : open) {
            System.assertEquals('Reassigned_Deactivation',
                l.Owner_Distribution__c,
                'AC6: the reason says why the owner changed');
            System.assertEquals(false, l.Owner_Distribution__c == 'Hand',
                'B4/ADR-4: the batch write is NOT stamped as a hand move');
            System.assertEquals(departing.Id, l.Owner_Prev__c,
                'AC6: the trail names the departed rep');
            System.assertEquals(true, l.Owner_Distributed__c,
                'AC6: still an automatic owner');
            System.assertEquals(REGION_RD, l.Owner_Region__c,
                'AC6: redistributed WITHIN the region (re-resolved from '
                + 'the country when Owner_Region__c was empty)');
            Integer held = perRep.containsKey(l.OwnerId)
                ? perRep.get(l.OwnerId) : 0;
            perRep.put(l.OwnerId, held + 1);
        }
        System.assertEquals(2, perRep.size(),
            'AC6: the two present colleagues share the orphaned leads');
        for (Id uid : perRep.keySet()) {
            System.assertEquals(2, perRep.get(uid),
                'AC2/AC6: 4 leads over 2 colleagues = 2 each');
            System.assertNotEquals(departing.Id, uid,
                'AC6: the deactivated rep holds nothing afterwards');
        }

        List<Lead> closed = readBack('rd-closed');
        System.assertEquals(1, closed.size(), 'fixture: one closed lead');
        System.assertEquals(departing.Id, closed[0].OwnerId,
            'AC6: the closed lead stays with the rep who worked it');
        System.assertEquals('Hand', closed[0].Owner_Distribution__c,
            'AC6: the scan never reads closed leads - the seed mark stands');
    }

    // ======================================================================
    // AC13 carry-over (O-1) · a hand move by an ACTIVE owner is never
    //       redistributed; only the orphaned lead of the departed rep moves.
    // ======================================================================
    @isTest
    static void rd02_active_hand_owner_untouched() {
        setupUsers();
        setupConfigRows();
        seedLeads(departing, 1, 0);
        // a second lead hand-held by an ACTIVE colleague (reps[2]): the seed
        // inserts it under reps[0] with an explicit owner -> Hand mark.
        System.runAs(reps[0]) {
            insert new Lead(
                Company = tag + ' rd-active',
                LastName = 'TEST-SCRUM-536',
                Country = 'DE',
                PostalCode = PREFIX_RD + '100',
                Status = 'Open - Not Contacted',
                OwnerId = reps[2].Id
            );
        }
        runRedistribution();

        List<Lead> active = readBack('rd-active');
        System.assertEquals(1, active.size(), 'fixture: one active lead');
        System.assertEquals(reps[2].Id, active[0].OwnerId,
            'AC13/O-1: the active owner keeps the lead');
        System.assertEquals('Hand', active[0].Owner_Distribution__c,
            'AC13: the hand mark is untouched');

        List<Lead> open = readBack('rd-open');
        System.assertEquals(1, open.size(), 'fixture: one orphaned lead');
        System.assertEquals('Reassigned_Deactivation',
            open[0].Owner_Distribution__c,
            'AC6/O-1: the orphan of the DEACTIVATED rep moves - hand marks '
            + 'protect active owners, not orphans');
        // Deterministic target: reps[2] already holds 1 open lead, so the
        // least-loaded eligible colleague is reps[0] (0 leads).
        System.assertEquals(reps[0].Id, open[0].OwnerId,
            'AC6: the least-loaded colleague of the region takes it');
    }

    // ======================================================================
    // AC4 during redistribution · nobody eligible and no absent-free rep
    //       left -> the QUEUE holds the orphaned lead (never lost), still
    //       with the Reassigned_Deactivation reason and the trail.
    // ======================================================================
    @isTest
    static void rd03_no_eligible_goes_to_queue() {
        setupUsers();
        Date today = Date.today();
        // The absence rows go in BEFORE the config rows (phase order, see
        // setupUsers): a trigger-driven Absence__c save after other
        // custom-object DML dies with tmpVar1 in AbsenceSyncHandler.
        System.runAs(reps[0]) {
            // the two present colleagues are on holiday as well: the region
            // has nobody to take over today.
            insert new Absence__c(
                Absent_User__c = reps[0].Id,
                Start__c = today.addDays(-1),
                End__c = null
            );
            insert new Absence__c(
                Absent_User__c = reps[2].Id,
                Start__c = today.addDays(-1),
                End__c = null
            );
        }
        setupConfigRows();
        seedLeads(departing, 2, 0);
        runRedistribution();

        List<Lead> open = readBack('rd-open');
        System.assertEquals(2, open.size(), 'fixture: two orphaned leads');
        for (Lead l : open) {
            System.assertEquals(fallbackQueueId(), l.OwnerId,
                'AC4: the sales-ops queue holds the lead - never lost');
            System.assertEquals('Reassigned_Deactivation',
                l.Owner_Distribution__c,
                'AC6: the reason still says it came from the deactivation');
            System.assertEquals(departing.Id, l.Owner_Prev__c,
                'AC6: the trail names the departed rep');
        }
    }
}