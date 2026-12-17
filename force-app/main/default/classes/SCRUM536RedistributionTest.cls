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
    private static Id psAbsenceRead = null;
    private static Id psAbsenceWrite = null;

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

    // The house SCRUM-488 fixture grants SCRUM457_AbsenceRead/Write to every
    // user it creates (fixture comment, probes 3/4: without them the probe
    // fails with 'Access to entity Absence__c denied'). The bundle mirrors
    // that - see SCRUM536AbsenceSkipTest.giveSalesGrants.
    private static void giveSalesGrants(User u) {
        assignPs(psConfigSet, u.Id);
        assignPs(psConfigRead, u.Id);
        assignPs(psTraceRead, u.Id);
        assignPs(psTraceSystem, u.Id);
        assignPs(psAbsenceRead, u.Id);
        assignPs(psAbsenceWrite, u.Id);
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
    // PHASE SPLIT: setupUsers() is setup DML only and runs first; any
    // Absence__c seeding happens BETWEEN the two phases. The reorder alone
    // did NOT fix the tmpVar1 throw (validate 0AfWU00000dzp7B0AQ) - the
    // measured fix is the house fixture grant state (SCRUM457_AbsenceRead/
    // Write, now in giveSalesGrants); see SCRUM536AbsenceSkipTest.mkAbsence
    // for the full measurement note.
    private static void setupUsers() {
        tag = 'TEST-SCRUM-536-RD-' + String.valueOf(DateTime.now().hour())
            + String.valueOf(DateTime.now().minute())
            + String.valueOf(DateTime.now().second());
        psConfigSet = lookupPs('SCRUM487_Config_Set');
        psConfigRead = lookupPs('SCRUM487_Config_Read');
        psTraceRead = lookupPs('SCRUM487_Lead_Trace_Read');
        psTraceSystem = lookupPs('SCRUM487_Trace_System');
        psAbsenceRead = lookupPs('SCRUM457_AbsenceRead');
        psAbsenceWrite = lookupPs('SCRUM457_AbsenceWrite');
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
                Countries__c = 'Germany'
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

    // Business DML inside the fixture savepoint. The owner is set with an
    // UPDATE after the insert, NOT with an explicit OwnerId on the insert:
    // house 487 measurement (docs/SCRUM-487-notizen.md, the ac09 red) -
    // CreatedById is not yet set in the before-insert trigger, the handPicked
    // check fails and the 487 distribution rewrites the owner (measured
    // 2026-12-16: seeds came back reason 'Country' under a distributed rep).
    // The UPDATE fires markHandMove (Hand mark) and keeps the lead out of the
    // distribution - exactly the state a deactivated rep leaves behind.
    private static void seedLeads(User owner, Integer openCount,
                                  Integer closedCount) {
        System.runAs(reps[0]) {
            List<Lead> leads = new List<Lead>();
            for (Integer i = 0; i < openCount; i++) {
                leads.add(new Lead(
                    Company = tag + ' rd-open-' + i,
                    LastName = 'TEST-SCRUM-536',
                    Country = 'Germany',
                    PostalCode = PREFIX_RD + '100',
                    Status = 'Open - Not Contacted'
                ));
            }
            for (Integer i = 0; i < closedCount; i++) {
                leads.add(new Lead(
                    Company = tag + ' rd-closed-' + i,
                    LastName = 'TEST-SCRUM-536',
                    Country = 'Germany',
                    PostalCode = PREFIX_RD + '100',
                    // MEASURED Lead status picklist (Test-Org 2026-12-16):
                    // Open - Not Contacted / Working - Contacted /
                    // Closed - Converted / Closed - Not Converted. The closed
                    // fixture uses the second closed value - the batch query
                    // (Status IN open set) never reads it.
                    Status = 'Closed - Not Converted'
                ));
            }
            insert leads;
            for (Lead l : leads) {
                l.OwnerId = owner.Id;
            }
            update leads;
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
        // The batch runs in its OWN transaction in production, where
        // loadOnce/seedCounts start cold and count from the database. This
        // test runs it inside the seed transaction, whose cache still carries
        // the insert path's tally - measured 2026-12-16 (test run
        // 707WU00001avuxk, rd02): the stale tally made the batch pick the
        // wrong "least loaded" rep. Reset the per-transaction cache so
        // seedCounts() measures the database truth.
        LeadOwnerDistributionConfig.loaded = false;
        LeadOwnerDistributionConfig.openCounts = null;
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
        // The seed mark is Hand or the distribution reason (the owner UPDATE
        // is a no-op when the insert distribution already picked the seed
        // owner) - what matters is that the batch NEVER stamped it.
        System.assertNotEquals('Reassigned_Deactivation',
            closed[0].Owner_Distribution__c,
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
        // a second lead hand-held by an ACTIVE colleague (reps[2]): inserted
        // under reps[0], owner set by UPDATE (same house 487 rule as
        // seedLeads - an explicit OwnerId on insert does not survive).
        System.runAs(reps[0]) {
            Lead activeLead = new Lead(
                Company = tag + ' rd-active',
                LastName = 'TEST-SCRUM-536',
                Country = 'Germany',
                PostalCode = PREFIX_RD + '100',
                Status = 'Open - Not Contacted'
            );
            insert activeLead;
            activeLead.OwnerId = reps[2].Id;
            update activeLead;
        }
        runRedistribution();

        List<Lead> active = readBack('rd-active');
        System.assertEquals(1, active.size(), 'fixture: one active lead');
        System.assertEquals(reps[2].Id, active[0].OwnerId,
            'AC13/O-1: the active owner keeps the lead');
        // Seed mark Hand or distribution reason (no-op UPDATE caveat, rd01);
        // the AC13 invariant is that the batch never stamped this lead.
        System.assertNotEquals('Reassigned_Deactivation',
            active[0].Owner_Distribution__c,
            'AC13: the hand mark is untouched - the batch never stamps a lead it did not redistribute');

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

    // ======================================================================
    // D8 tier during redistribution · the config unreadable in this
    //       transaction -> the batch mirrors the insert path's FLS gate: a
    //       countable Config_Zugang trace, no owner write, the lead is never
    //       silently dropped. Seeded by a colleague holding ONLY
    //       Trace_System (Lead write, no roster reads): the insert trigger
    //       sets loadFailed in the once-per-transaction cache, and the
    //       batch - same transaction, cache still warm - takes the mirrored
    //       tier. Also lifts the batch coverage over the 75 % gate (this is
    //       its loadFailed branch, previously unexercised).
    // ======================================================================
    @isTest
    static void rd04_unreadable_config_trace_only() {
        setupUsers();
        setupConfigRows();
        User noAccess = mkTestUser(tag + '-NA');
        // Trace_System grants the Lead trace fields but NOT the roster reads
        // (DiscountApprovalManager__c.Region__c / Rotation_Seq__c - exactly
        // the two fields refreshForeignVisibility() checks), so the FLS gate
        // fires for this creator and loadFailed stays cached for the
        // transaction.
        assignPs(psTraceSystem, noAccess.Id);
        System.runAs(noAccess) {
            insert new Lead(
                Company = tag + ' rd-na',
                LastName = 'TEST-SCRUM-536',
                Country = 'Germany',
                PostalCode = PREFIX_RD + '100',
                Status = 'Open - Not Contacted'
            );
        }
        Lead seeded = readBack('rd-na')[0];
        System.assertEquals(noAccess.Id, seeded.OwnerId,
            'D8: the insert path decided nothing - the creator keeps the lead');
        System.assertEquals('Config_Zugang', seeded.Owner_Distribution__c,
            'D8: the insert-path trace stands');

        // Deactivation (fresh sObject, house 459) puts the lead into the
        // batch scope; the warm cache still says loadFailed.
        update new User(Id = noAccess.Id, IsActive = false);
        Test.startTest();
        new LeadRedistributionScheduler().execute(null);
        Test.stopTest();

        Lead after = readBack('rd-na')[0];
        System.assertEquals('Config_Zugang', after.Owner_Distribution__c,
            'D8: the batch mirrors the tier - countable trace, no reassignment');
        System.assertEquals(noAccess.Id, after.OwnerId,
            'D8: the lead is never silently dropped - it stays countable');
    }

    // ======================================================================
    // ADR-3 round trip (SCRUM-536, closes the test gap the F14 defect hid
    // behind) · a lead that fell into the fallback QUEUE can be moved back
    // out to a person. Owner_Prev__c is a Lookup(User); the queue predecessor
    // is a Group Id and must NOT be written into it (save-time rejection the
    // handler try/catch cannot catch). Two halves:
    //   (1) hand reassignment queue -> user: the UPDATE succeeds, is stamped
    //       'Hand' (AC13 applies to queue->user like user->user) and
    //       Owner_Prev__c stays null;
    //   (2) a queue-owned lead converts via LeadConvert.setOwnerId(user)
    //       (the probe form A that was red before the guard).
    // ======================================================================
    @isTest
    static void rd05_queue_to_user_handmove_and_convert() {
        setupUsers();
        // An unmapped country resolves to no region -> the fallback queue.
        // 'Italy' is a REAL country value, so it passes Prod's Lead.Country
        // validation (the synthetic 'TestUnmapped536' tripped a Prod
        // FIELD_INTEGRITY_EXCEPTION at insert - see the F14 drift-gate run),
        // and no 536 region row claims Italy, so the lead is queue-owned
        // regardless of what the org config holds.
        Lead qm;
        System.runAs(reps[0]) {
            qm = new Lead(
                Company = tag + ' rd-qhm',
                LastName = 'TEST-SCRUM-536',
                Country = 'Italy',
                Status = 'Open - Not Contacted'
            );
            insert qm;
        }
        Lead seeded = [
            SELECT OwnerId, Owner_Distribution__c, Owner_Prev__c
            FROM Lead WHERE Id = :qm.Id
        ];
        System.assertEquals(fallbackQueueId(), seeded.OwnerId,
            'precondition: the unmapped lead fell into the fallback queue');

        // (1) hand reassignment queue -> user. Fresh sObject (house 459).
        System.runAs(reps[0]) {
            update new Lead(Id = qm.Id, OwnerId = reps[1].Id);
        }
        Lead moved = [
            SELECT OwnerId, Owner_Distribution__c, Owner_Prev__c
            FROM Lead WHERE Id = :qm.Id
        ];
        System.assertEquals(reps[1].Id, moved.OwnerId,
            'ADR-3: the queue->user hand move saves - a Group predecessor '
            + 'no longer breaks the Previous owner User lookup');
        System.assertEquals('Hand', moved.Owner_Distribution__c,
            'AC13: the hand move is stamped like any user->user move');
        System.assertEquals(null, moved.Owner_Prev__c,
            'ADR-3: a Group predecessor is NOT written into the User lookup');

        // (2) a queue-owned lead converts with an explicit user owner.
        Lead qc;
        System.runAs(reps[0]) {
            qc = new Lead(
                Company = tag + ' rd-qconv',
                LastName = 'TEST-SCRUM-536',
                Country = 'Italy',
                Status = 'Open - Not Contacted'
            );
            insert qc;
        }
        Lead qcSeeded = [SELECT OwnerId FROM Lead WHERE Id = :qc.Id];
        System.assertEquals(fallbackQueueId(), qcSeeded.OwnerId,
            'precondition: the second lead is queue-owned too');
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(qc.Id);
        lc.setConvertedStatus('Closed - Converted');
        lc.setOwnerId(reps[1].Id);
        // SCRUM-536 / MIXED_DML: the conversion is business DML and runs INSIDE a
        // runAs block (house 476 pattern: PSA setup strictly first, all business
        // DML - conversion included - under one runAs savepoint). Converting in the
        // admin context after the runAs lead DML tripped MIXED_DML_OPERATION
        // (setup PermissionSetAssignment vs non-setup Lead). The converting user is
        // the new owner, exactly as 476 does it.
        Database.LeadConvertResult res;
        System.runAs(reps[1]) {
            res = Database.convertLead(lc);
        }
        System.assert(res.isSuccess(),
            'ADR-3: a queue-owned lead converts once an explicit user owner '
            + 'is named: ' + res.getErrors());
    }
}