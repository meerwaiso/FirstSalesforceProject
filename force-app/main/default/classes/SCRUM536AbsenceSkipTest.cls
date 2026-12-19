/**
 * [SCRUM-536] AC3/AC4 · the absence skip and the queue tier when a region has
 * nobody available TODAY.
 *
 * AC3: a rep with an active absence window receives ZERO new leads while
 * absent and is simply skipped (no Skipped_Absent trace write - ADR-5). An
 * OPEN window (End__c null) counts as absent until edited (O-5, PO-confirmed
 * in comment 24691 - a deliberate deviation from the 457 "blank End__c =
 * incomplete" reading). A window that has not started yet, or has already
 * ended, does NOT make the rep absent.
 *
 * AC4: a region whose reps are ALL absent goes to the fallback QUEUE - the
 * lead is never lost, and the reason (Region_Ohne_Eligible) makes the state
 * countable in the fairness report.
 *
 * Absence__c is measured: OWD Private, org-only object (SCRUM-457 mirror),
 * Start__c/End__c are DATE fields, Absent_User__c a User lookup. The config
 * read runs once per transaction (Config cache, ADR-5) - the fixture rows
 * below are therefore created BEFORE the leads, in the same savepoint class
 * (house ordering: setup DML first, business DML inside one runAs).
 *
 * Determinism (SCRUM-540): every window boundary below is computed from
 * triggerToday(), the Date.today() of the runAs(reps[0]) context - the very
 * context the distribution trigger evaluates Date.today() in
 * (LeadOwnerDistributionConfig L192, Europe/Berlin). Fixture and trigger
 * therefore see the SAME calendar day by construction, whatever time zone
 * the validating user (CI runner) lives in. The old Date.today() in the
 * test body could land a day ahead of Berlin's date around midnight UTC,
 * which made a FUTURE window read as already started - as03 saw 2 instead
 * of 3 owners (Prod validation 0Afg500000HudT7CAJ, 18.12. after 23:00 UTC).
 * House pattern: SCRUM504LastContactTest.closerToday() (measured 2026-12-05)
 * and SCRUM-517 ADR-4 (511-Flake) - same failure class, same fix.
 *
 * @author developer-agent
 * @date 2026-12-16
 */
@isTest
public class SCRUM536AbsenceSkipTest {
    private static String tag = null;

    private static final String REGION_ABS = 'TEST-SCRUM-536-ABS';
    private static final String PREFIX_ABS = '94';

    private static List<User> reps = null;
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
    // user it creates ("The created Users need what a standing user has on
    // Absence__c, or the probe fails with 'Access to entity Absence__c
    // denied'" - fixture comment, probes 3/4). The bundle mirrors that: the
    // reps must hold the absence grants, or the fixture's trigger-driven
    // Absence__c saves die before the behaviour under test runs.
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

    // ---- phase 1: setup DML only (Users + PSA), System context, first ----
    private static void setupUsers() {
        tag = 'TEST-SCRUM-536-AB-' + String.valueOf(DateTime.now().hour())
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
    }

    /** Date.today() aus der Perspektive des Kontexts, in dem der Trigger
     *  laeuft: insertLeads/mkAbsence laufen unter runAs(reps[0]),
     *  reps[0] ist Europe/Berlin. Damit Fixture und Config-L192
     *  dieselben Kalendertag sehen — unabhaengig von der TZ des
     *  validierenden Users (Hausmuster SCRUM504LastContactTest.closerToday,
     *  gemessen 2026-12-05; SCRUM-517 ADR-4 / 511-Flake).
     *  Voraussetzung: setupUsers() zuerst (reps[0] muss existieren). */
    private static Date triggerToday() {
        Date d;
        System.runAs(reps[0]) { d = Date.today(); }
        return d;
    }

    // ---- phase 3: the fixture config rows (custom-object DML) ------------
    private static void setupConfigRows() {
        System.runAs(reps[0]) {
            SalesRegionAssignment__c r = new SalesRegionAssignment__c(
                Region_Name__c = REGION_ABS,
                Postal_Areas__c = PREFIX_ABS,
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

    // ---- phase 2: the absence windows (custom-object DML) ----------------
    // The tmpVar1 throw seen in validate 0AfWU00000dznjh0AA and
    // 0AfWU00000dzp7B0AQ SURVIVED the phase reorder - that hypothesis is
    // falsified (0AfWU00000dzp7B0AQ ran the reordered shape and still
    // threw). The measured difference to the house repro
    // SCRUM488AbsenceFixtureTest - 10/10 green on 2026-12-16, including
    // trigger-driven inserts under runAs of a created user - is the GRANT
    // STATE: the fixture users hold SCRUM457_AbsenceRead/Write, the reps
    // here did not (giveSalesGrants now mirrors the fixture). The windows
    // are still seeded before the config rows: harmless, and it keeps the
    // trigger save away from other custom-object DML.
    private static void mkAbsence(User u, Date start, Date endDate) {
        System.runAs(reps[0]) {
            insert new Absence__c(
                Absent_User__c = u.Id,
                Start__c = start,
                End__c = endDate
            );
        }
    }

    private static void insertLeads(Integer n) {
        System.runAs(reps[0]) {
            List<Lead> leads = new List<Lead>();
            for (Integer i = 0; i < n; i++) {
                leads.add(new Lead(
                    Company = tag + ' AB ' + i,
                    LastName = 'TEST-SCRUM-536',
                    Country = 'Germany',
                    PostalCode = PREFIX_ABS + '100',
                    Status = 'Open - Not Contacted'
                ));
            }
            insert leads;
        }
    }

    private static List<Lead> readBack() {
        String likeTag = '%' + tag + ' AB%';
        return [
            SELECT Id, OwnerId, Owner_Distribution__c, Owner_Region__c,
                   Owner_Distributed__c
            FROM Lead
            WHERE Company LIKE :likeTag
        ];
    }

    private static Map<Id, Integer> tally(List<Lead> leads) {
        Map<Id, Integer> perRep = new Map<Id, Integer>();
        for (Lead l : leads) {
            Integer held = perRep.containsKey(l.OwnerId)
                ? perRep.get(l.OwnerId) : 0;
            perRep.put(l.OwnerId, held + 1);
        }
        return perRep;
    }

    // ======================================================================
    // AC3 · the absent colleague is skipped: 6 leads, one rep on holiday ->
    //       the other two take 3 each, the absent one takes ZERO.
    // ======================================================================
    @isTest
    static void as01_absent_rep_gets_zero() {
        setupUsers();
        Date today = triggerToday();
        mkAbsence(reps[1], today.addDays(-1), today.addDays(1));
        setupConfigRows();
        insertLeads(6);
        List<Lead> got = readBack();
        System.assertEquals(6, got.size(), 'fixture: six leads');
        Map<Id, Integer> perRep = tally(got);
        System.assertEquals(false, perRep.containsKey(reps[1].Id),
            'AC3: the absent rep received nothing while absent');
        System.assertEquals(2, perRep.size(),
            'AC3: the two present colleagues share the region');
        for (Id uid : perRep.keySet()) {
            System.assertEquals(3, perRep.get(uid),
                'AC3: 6 leads over 2 present colleagues = 3 each');
        }
        for (Lead l : got) {
            System.assertEquals(REGION_ABS, l.Owner_Region__c,
                'AC3: the region is unchanged by the skip');
            // 'Country', not 'Region': the fixture lead carries Country='Germany'
            // and the region claims Germany in Countries__c, so the country rule
            // resolves FIRST (ADR-2). The point of this assertion is the
            // ABSENCE: no Skipped_Absent trace write (ADR-5) - the reason is
            // the plain resolution reason (measured 2026-12-16, test run
            // 707WU00001avuxk: 'Region' was the pre-country-first expectation).
            System.assertEquals('Country', l.Owner_Distribution__c,
                'AC3: no Skipped_Absent trace write (ADR-5) - the reason '
                + 'stays the resolution rule');
        }
    }

    // ======================================================================
    // AC3 / O-5 · an OPEN window (End__c null) means absent until edited.
    // ======================================================================
    @isTest
    static void as02_open_window_means_absent() {
        setupUsers();
        mkAbsence(reps[1], triggerToday().addDays(-1), null);
        setupConfigRows();
        insertLeads(3);
        List<Lead> got = readBack();
        System.assertEquals(3, got.size(), 'fixture: three leads');
        Map<Id, Integer> perRep = tally(got);
        System.assertEquals(false, perRep.containsKey(reps[1].Id),
            'O-5: an open absence window skips the rep (absent until edited)');
        System.assertEquals(2, perRep.size(),
            'AC3: the two present colleagues share');
    }

    // ======================================================================
    // AC3 · a window that has NOT started yet does not make anyone absent.
    // ======================================================================
    @isTest
    static void as03_future_window_not_absent() {
        setupUsers();
        mkAbsence(reps[1], triggerToday().addDays(1), triggerToday().addDays(5));
        setupConfigRows();
        insertLeads(3);
        List<Lead> got = readBack();
        Map<Id, Integer> perRep = tally(got);
        System.assertEquals(3, perRep.size(),
            'AC3: a future window changes nothing - all three are eligible');
        for (Id uid : perRep.keySet()) {
            System.assertEquals(1, perRep.get(uid),
                'AC3: 3 leads over 3 colleagues = 1 each');
        }
    }

    // ======================================================================
    // AC3 · a window that has ALREADY ended does not make anyone absent.
    // ======================================================================
    @isTest
    static void as04_past_window_not_absent() {
        setupUsers();
        mkAbsence(reps[1], triggerToday().addDays(-5), triggerToday().addDays(-1));
        setupConfigRows();
        insertLeads(3);
        List<Lead> got = readBack();
        Map<Id, Integer> perRep = tally(got);
        System.assertEquals(3, perRep.size(),
            'AC3: a past window changes nothing - all three are eligible');
        for (Id uid : perRep.keySet()) {
            System.assertEquals(1, perRep.get(uid),
                'AC3: 3 leads over 3 colleagues = 1 each');
        }
    }

    // ======================================================================
    // AC4 · the whole region absent -> the fallback QUEUE holds the leads:
    //       never lost, and the reason makes it countable in the report.
    // ======================================================================
    @isTest
    static void as05_all_absent_goes_to_queue() {
        setupUsers();
        Date today = triggerToday();
        for (User u : reps) {
            mkAbsence(u, today.addDays(-1), null);
        }
        setupConfigRows();
        insertLeads(2);
        List<Lead> got = readBack();
        System.assertEquals(2, got.size(), 'fixture: two leads');
        for (Lead l : got) {
            System.assertEquals(fallbackQueueId(), l.OwnerId,
                'AC4: the sales-ops queue holds the lead - never lost');
            System.assertEquals('Region_Ohne_Eligible', l.Owner_Distribution__c,
                'AC4: the reason shows WHY the queue took it');
            System.assertEquals(REGION_ABS, l.Owner_Region__c,
                'AC4: the region was resolved, it simply has nobody today');
            System.assertEquals(true, l.Owner_Distributed__c,
                'AC4: an automatic owner (the queue)');
        }
    }
}