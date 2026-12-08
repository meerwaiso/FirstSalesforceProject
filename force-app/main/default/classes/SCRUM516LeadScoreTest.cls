/**
 * [SCRUM-516] Behaviour fixtures for the lead score (T2-T5, AC1/AC3/AC4):
 * the four signals, the clamp, the reason text, the exit clearing, the
 * rebuilder and the validation rule.
 *
 * FIXTURE ISOLATION: the config table is global and the trigger reads ALL
 * rows. Every test therefore starts by DELETING every config row (admin
 * context, rolled back with the test) and inserting its own TEST rows —
 * otherwise rows seeded live in Test-Org (AC2/AC5 demo data) would leak into
 * the assertions. House pattern: SCRUM487OwnerDistributionTest fixtures.
 *
 * MIXED_DML (house rule, CI red otherwise): every setup write (Users,
 * PermissionSetAssignment, config rows) comes BEFORE the first business
 * write; business DML and SOQL run INSIDE System.runAs of a fixture sales
 * user — the same grants a sales user has in the released org (OP-1/R1:
 * SCRUM516_LeadScore_Read = score fields readable + config readable).
 *
 * T2 (design): the last test re-probes the ADR-3 write assumption in THIS
 * org — a user whose FLS on the score fields is editable=false saves a lead
 * and the trigger still writes the score (SCRUM-436 probe form).
 *
 * @author developer-agent
 * @date 2026-12-08
 */
@isTest
public class SCRUM516LeadScoreTest {

    // ---- fixture config (TEST rows; deleted+recreated per test) -----------
    // Size: 0-100 -> 10 P; 101+ (unbounded) -> 20 P
    // Industry: Technology -> 15 P; Source: Web -> 20 P; Interest -> 25 P

    private static Id psRead;

    private static Profile stdUser;

    private static User adminUser;

    private static void baseSetup() {
        // SOQL ONLY — no DML in here. MIXED_DML house rule (SCRUM487 shape,
        // measured red otherwise in this org): every SETUP write (User,
        // PermissionSetAssignment) runs first in system context; EVERY non-setup
        // write (config fixtures, business DML) then runs INSIDE a runAs
        // savepoint. setupConfig() wraps the config fixtures in runAs(admin).
        psRead = lookupPs('SCRUM516_LeadScore_Read');
        stdUser = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
    }

    // Running user = the test runner (System Administrator here). runAs on it
    // gives the config-fixture savepoint full CRUD (delete + create) without
    // granting anyone a delete PS. House: SCRUM488AbsenceFixtureTest.
    private static User admin() {
        if (adminUser == null) {
            adminUser = new User(Id = UserInfo.getUserId());
        }
        return adminUser;
    }

    private static void clearConfig() {
        // Clean slate: the live Test-Org may hold seeded config rows (AC2/AC5
        // demo data); the trigger reads ALL rows, so fixtures must own them.
        // (Test context: the delete rolls back with the test.)
        DELETE [SELECT Id FROM Lead_Score_Config__c];
    }

    // Config fixture rows. ONE bulk insert = ONE config-trigger firing = ONE
    // rebuild batch enqueued (five separate inserts fired the trigger five
    // times and enqueued five full-stock rebuilds — measured slow and risky).
    // The batch runs as the test runner and re-scores the open stock; it is
    // harmless to the assertions (same fixture config -> same scores) and the
    // lead trigger scores the test lead synchronously in the business savepoint.
    private static void seedFixtureConfig() {
        List<Lead_Score_Config__c> rows = new List<Lead_Score_Config__c>();
        rows.add(new Lead_Score_Config__c(
            Signal__c = 'Size', Band_von__c = 0, Band_bis__c = 100, Points__c = 10));
        rows.add(new Lead_Score_Config__c(
            Signal__c = 'Size', Band_von__c = 101, Points__c = 20));
        rows.add(new Lead_Score_Config__c(
            Signal__c = 'Industry', Match_Value__c = 'Technology', Points__c = 15));
        rows.add(new Lead_Score_Config__c(
            Signal__c = 'Source', Match_Value__c = 'Web', Points__c = 20));
        rows.add(new Lead_Score_Config__c(
            Signal__c = 'Interest', Match_Value__c = 'Completed_Activity',
            Points__c = 25));
        insert rows;
    }

    // Full clean-slate + standard fixture, all inside the admin savepoint.
    private static void resetFixtureConfig() {
        System.runAs(admin()) {
            clearConfig();
            seedFixtureConfig();
        }
    }

    private static User mkSalesUser(String n) {
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = stdUser.Id,
            LastName = 'SCRUM-516 ' + n,
            Alias = ('s516' + n).left(8),
            Email = 'scr516_' + n + '_' + stamp + '@example.invalid',
            Username = 'scr516_' + n + '_' + stamp + '@example.invalid',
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
                + ' is deployed in Test-Org (phase 3 of the deploy)');
        return found[0].Id;
    }

    private static void giveReadPs(User u) {
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = psRead);
    }

    private static Lead mkLead(String company, String industry,
                               String source, Integer employees) {
        Lead l = new Lead(
            Company = company, LastName = 'Scoring',
            Status = 'Open - Not Contacted');
        l.Industry = industry;
        l.LeadSource = source;
        l.NumberOfEmployees = employees;
        return l;
    }

    private static Lead requery(Id leadId) {
        return [SELECT Id, Lead_Score__c, Lead_Score_Reason__c, Status,
                       IsConverted
                FROM Lead WHERE Id = :leadId];
    }

    // ----------------------------------------------------------------------
    // AC1/T4: all four signals, sum and reason text
    // ----------------------------------------------------------------------
    @isTest
    static void insert_openLeadWithAllSignals_getsScoreAndReason() {
        baseSetup();
        User u = mkSalesUser('all');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-ALL', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
        }
        Lead check = requery(leadId);
        // 10 (size 0-100) + 15 (Technology) + 20 (Web) = 45, no task yet.
        System.assertEquals(45, check.Lead_Score__c,
            'size+industry+source must sum to 45');
        System.assertEquals(
            'Größe: 10 P | Branche: 15 P | Quelle: 20 P | Aktivität: 0 P | Summe: 45',
            check.Lead_Score_Reason__c,
            'reason lists all four signals, also the 0-point one');
    }

    @isTest
    static void completedTask_addsInterestSignal() {
        baseSetup();
        User u = mkSalesUser('task');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-TASK', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
            insert new Task(
                WhoId = leadId, Status = 'Completed',
                Subject = 'TEST-516 interest', Priority = 'Normal');
        }
        Lead check = requery(leadId);
        // 45 + 25 (interest) = 70.
        System.assertEquals(70, check.Lead_Score__c,
            'a completed task must add the interest points');
        System.assert(
            check.Lead_Score_Reason__c.contains('Aktivität: 25 P'),
            'reason must show the interest share');
    }

    @isTest
    static void nonCompletedTask_addsNoInterest() {
        baseSetup();
        User u = mkSalesUser('notask');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-NT', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
            insert new Task(
                WhoId = leadId, Status = 'In Progress',
                Subject = 'TEST-516 not done', Priority = 'Normal');
        }
        Lead check = requery(leadId);
        System.assertEquals(45, check.Lead_Score__c,
            'an unfinished task must not add interest points');
    }

    @isTest
    static void missingValues_scoreZeroPerSignal() {
        baseSetup();
        User u = mkSalesUser('blank');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            // No Industry, no LeadSource, no NumberOfEmployees (PO assumption:
            // a missing value counts the signal with 0).
            Lead l = new Lead(
                Company = 'TEST-516-BLANK', LastName = 'Scoring',
                Status = 'Open - Not Contacted');
            insert l;
            leadId = l.Id;
        }
        Lead check = requery(leadId);
        System.assertEquals(0, check.Lead_Score__c,
            'a lead without any signal value scores 0, not null');
        System.assertEquals(
            'Größe: 0 P | Branche: 0 P | Quelle: 0 P | Aktivität: 0 P | Summe: 0',
            check.Lead_Score_Reason__c);
    }

    // ----------------------------------------------------------------------
    // AC3: auto-update on relevant-field change
    // ----------------------------------------------------------------------
    @isTest
    static void update_relevantField_recomputes() {
        baseSetup();
        User u = mkSalesUser('upd');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-UPD', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
            l.Industry = 'Banking'; // no Banking row -> industry drops to 0
            update l;
        }
        Lead check = requery(leadId);
        System.assertEquals(30, check.Lead_Score__c,
            'changing Industry to an unconfigured value must recompute (45->30)');
    }

    @isTest
    static void update_irrelevantField_keepsScore() {
        baseSetup();
        User u = mkSalesUser('keep');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-KEEP', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
            l.Company = 'TEST-516-KEEP-renamed'; // not a score signal
            update l;
        }
        Lead check = requery(leadId);
        System.assertEquals(45, check.Lead_Score__c,
            'an edit of an irrelevant field must not change the score');
    }

    // ----------------------------------------------------------------------
    // AC4: no score after conversion / disqualification
    // ----------------------------------------------------------------------
    @isTest
    static void disqualify_clearsScore() {
        baseSetup();
        User u = mkSalesUser('dq');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-DQ', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
            l.Status = 'Closed - Not Converted';
            update l;
        }
        Lead check = requery(leadId);
        System.assert(check.Lead_Score__c == null,
            'a disqualified lead must carry no score');
        System.assert(check.Lead_Score_Reason__c == null,
            'a disqualified lead must carry no reason');
    }

    @isTest
    static void convert_clearsScore() {
        baseSetup();
        User u = mkSalesUser('conv');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-CONV', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
        }
        // Conversion runs in the ADMIN savepoint, not runAs(u). Reason:
        // convertLead creates an Account-linked Contact, which fires
        // ContactLeftGuardTrigger -> SCRUM453ContactLeftHandler.recompute,
        // which reads SCRUM-453's own Account fields (Contacts_Without_Mark__c
        // etc.) UNGUARDED. Verified 2026-12-08: the field EXISTS (SELECT
        // Contacts_Without_Mark__c FROM Account succeeds as admin) — the test
        // failure was "No such column", i.e. FLS: a Standard User without
        // SCRUM453's grant cannot read it, so the conversion dies. That is a
        // cross-ticket SCRUM-453 concern (its handler should read in system
        // mode), NOT this feature's. Admin has the FLS, so the conversion
        // completes and MY logic — the IsConverted flip clearing the score
        // (LeadScoreTrigger after-update -> isOpen=false -> AC4 null write) —
        // is what this test exercises.
        System.runAs(admin()) {
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(leadId);
            lc.setConvertedStatus('Closed - Converted');
            Database.convertLead(lc);
        }
        Lead check = requery(leadId);
        System.assert(check.IsConverted, 'precondition: the lead converted');
        System.assert(check.Lead_Score__c == null,
            'a converted lead must carry no score');
        System.assert(check.Lead_Score_Reason__c == null,
            'a converted lead must carry no reason');
    }

    // ----------------------------------------------------------------------
    // ADR-4/AC1: clamp and overlapping bands
    // ----------------------------------------------------------------------
    @isTest
    static void clamp_above100_stores100() {
        baseSetup();
        User u = mkSalesUser('clamp');
        giveReadPs(u);
        Id leadId;
        // Config fixtures inside the admin savepoint (MIXED_DML house rule).
        System.runAs(admin()) {
            clearConfig();
            // Pfleme a sum above 100 on purpose: size 60 + industry 50 +
            // source 40 + interest 30 = 180 -> clamp holds AC1.
            insert new Lead_Score_Config__c(
                Signal__c = 'Size', Band_von__c = 0, Points__c = 60);
            insert new Lead_Score_Config__c(
                Signal__c = 'Industry', Match_Value__c = 'Technology', Points__c = 50);
            insert new Lead_Score_Config__c(
                Signal__c = 'Source', Match_Value__c = 'Web', Points__c = 40);
            insert new Lead_Score_Config__c(
                Signal__c = 'Interest', Match_Value__c = 'Completed_Activity',
                Points__c = 30);
        }
        System.runAs(u) {
            Lead l = mkLead('TEST-516-CLAMP', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
            insert new Task(
                WhoId = leadId, Status = 'Completed',
                Subject = 'TEST-516 clamp', Priority = 'Normal');
        }
        Lead check = requery(leadId);
        System.assertEquals(100, check.Lead_Score__c,
            'the score must clamp at 100 (AC1)');
        System.assert(
            check.Lead_Score_Reason__c.contains('Summe: 100'),
            'the reason must show the clamped total');
    }

    @isTest
    static void overlappingBands_highestPointsWins() {
        baseSetup();
        User u = mkSalesUser('ovl');
        giveReadPs(u);
        Id leadId;
        // Config fixtures inside the admin savepoint (MIXED_DML house rule).
        System.runAs(admin()) {
            clearConfig();
            // Two overlapping bands (a Pflege error): 0-100 -> 10 P AND 50-150
            // -> 30 P. A lead with 50 employees matches both -> 30 wins (ADR-4,
            // deterministic, not "first hit").
            insert new Lead_Score_Config__c(
                Signal__c = 'Size', Band_von__c = 0, Band_bis__c = 100, Points__c = 10);
            insert new Lead_Score_Config__c(
                Signal__c = 'Size', Band_von__c = 50, Band_bis__c = 150, Points__c = 30);
        }
        System.runAs(u) {
            Lead l = mkLead('TEST-516-OVL', null, null, 50);
            insert l;
            leadId = l.Id;
        }
        Lead check = requery(leadId);
        System.assertEquals(30, check.Lead_Score__c,
            'overlapping bands: the highest points win');
    }

    // ----------------------------------------------------------------------
    // AC5/T5: rebuilder backfills, skips closed leads, is idempotent
    // ----------------------------------------------------------------------
    @isTest
    static void rebuilder_backfillsAllOpenLeads_skipsClosed_idempotent() {
        baseSetup();
        User u = mkSalesUser('rb');
        giveReadPs(u);
        Id openLead;
        Id closedLead;
        System.runAs(u) {
            Lead l1 = mkLead('TEST-516-RB1', 'Technology', 'Web', 50);
            insert l1;
            openLead = l1.Id;
            Lead l2 = new Lead(
                Company = 'TEST-516-RB2', LastName = 'Scoring',
                Status = 'Closed - Not Converted', Industry = 'Technology');
            insert l2;
            closedLead = l2.Id;
        }
        // Simulate the pre-backfill state: scores null on every open lead
        // (admin DML bypasses FLS — the same write the live backfill does).
        // Inside the admin savepoint: non-setup DML after the PSA would be
        // MIXED_DML otherwise (house rule, measured red 2026-12-08).
        List<Lead> toNull = [SELECT Id FROM Lead
                             WHERE Company LIKE 'TEST-516-RB%'];
        List<Lead> nullWrite = new List<Lead>();
        for (Lead l : toNull) {
            nullWrite.add(new Lead(Id = l.Id, Lead_Score__c = null,
                                   Lead_Score_Reason__c = null));
        }
        System.runAs(admin()) {
            update nullWrite;
        }

        // Config arrives only now (the live order: fields deploy first,
        // Marketing fills the points later).
        //
        // Test-Konstraint (house SCRUM367OpenCasesRebuildTest, measured red here
        // 2026-12-08): Test.startTest() is allowed ONCE per test method — a
        // second call throws System.FinalException «Testing already started».
        // Both rebuild runs therefore start in ONE block; the batches run in
        // start-order, each in its own transaction. resetFixtureConfig()'s insert
        // fires the config trigger (enqueues its own AC2 rebuild + invalidate()s
        // the cache), then the two explicit runs prove backfill AND idempotency.
        // 516 has NO run-log object (design), so idempotency is proven by score
        // STABILITY: the batch SETs the score, never increments — two runs must
        // still land on 45, a drifting/accumulating batch would not.
        Test.startTest();
        resetFixtureConfig();
        // Default batch size — house SCRUM367OpenCasesRebuildTest calls
        // startRebuild() too. The ~71 open leads then fit ONE chunk per batch,
        // so the config trigger's rebuild + the two explicit runs are 3 chunks
        // total: no governor risk. Size 2 (36 per-chunk task queries each, since
        // computeForLeads runs ONE Task aggregate per call) sat on the SOQL/CPU
        // ceiling — measured risk red 2026-12-08. startRebuild() also covers the
        // no-code button path (sforce.apex.execute).
        LeadScoreRebuilder.startRebuild();   // run 1: backfill
        LeadScoreRebuilder.startRebuild();   // run 2: idempotency
        Test.stopTest();

        Lead openCheck = requery(openLead);
        // After TWO rebuild runs the score is exactly 45 and the reason present:
        // the batch SETs the score, never increments — a stable 45 across two
        // runs IS the idempotency proof (no run-log object in 516 to count
        // corrections); an accumulating/drifting batch would land off 45.
        System.assertEquals(45, openCheck.Lead_Score__c,
            'rebuilder backfills the open lead to 45 and stays there across two runs');
        Lead closedCheck = requery(closedLead);
        System.assert(closedCheck.Lead_Score__c == null,
            'the rebuilder must skip disqualified leads (AC4)');
        System.assert(String.isNotBlank(openCheck.Lead_Score_Reason__c),
            'reason present and stable across two runs');
    }

    @isTest
    static void recomputeAll_processesOpenLeads_only() {
        baseSetup();
        User u = mkSalesUser('rc');
        giveReadPs(u);
        resetFixtureConfig();
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-RC', 'Technology', 'Web', 50);
            insert l;
            leadId = l.Id;
        }
        // Null it out, then heal via the anonymous entry point. Both inside
        // the admin savepoint (non-setup DML after the PSA = MIXED_DML).
        Integer processed;
        System.runAs(admin()) {
            update new Lead(Id = leadId, Lead_Score__c = null,
                            Lead_Score_Reason__c = null);
            processed = LeadScoreService.recomputeAll();
        }
        System.assert(processed > 0, 'recomputeAll must report progress');
        Lead check = requery(leadId);
        System.assertEquals(45, check.Lead_Score__c,
            'recomputeAll must heal the nulled open lead');
    }

    // ----------------------------------------------------------------------
    // AC2 mechanism: a config change enqueues the async rebuild and every
    // open lead shows the new score without IT involvement.
    // ----------------------------------------------------------------------
    @isTest
    static void ac2_configChange_rebuildsOpenLeads() {
        baseSetup();
        User u = mkSalesUser('ac2');
        giveReadPs(u);
        Id leadId;
        // Clean slate inside the admin savepoint: empty config -> insert scores 0.
        System.runAs(admin()) {
            clearConfig();
        }
        System.runAs(u) {
            Lead l = mkLead('TEST-516-AC2', 'Technology', 'Web', 50);
            insert l; // empty config -> score 0 (not loadFailed)
            leadId = l.Id;
        }
        System.assertEquals(0, requery(leadId).Lead_Score__c,
            'precondition: without config the score is 0');
        // Marketing adds a point value (admin savepoint). The config trigger
        // enqueues the rebuild; the window runs it.
        Test.startTest();
        System.runAs(admin()) {
            insert new Lead_Score_Config__c(
                Signal__c = 'Industry', Match_Value__c = 'Technology',
                Points__c = 15);
        }
        Test.stopTest();
        Lead check = requery(leadId);
        System.assertEquals(15, check.Lead_Score__c,
            'AC2: the config change must re-score the open lead');
    }

    // ----------------------------------------------------------------------
    // T3: validation rule Row_Konsistent (valid + invalid rows)
    // ----------------------------------------------------------------------
    @isTest
    static void vr_sizeRow_validAndInvalid() {
        baseSetup();
        // VALID: Size with Band_von, Band_bis empty (= unlimited), no Match_Value.
        insert new Lead_Score_Config__c(
            Signal__c = 'Size', Band_von__c = 0, Points__c = 10);
        // INVALID: Size without Band_von.
        try {
            insert new Lead_Score_Config__c(Signal__c = 'Size', Points__c = 10);
            System.assert(false, 'Size row without Band_von must be refused');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('Band von')
                          || e.getMessage().contains('FIELD_CUSTOM_VALIDATION'),
                          'expected the Row_Konsistent refusal, got: '
                              + e.getMessage());
        }
        // INVALID: Size with a Match_Value.
        try {
            insert new Lead_Score_Config__c(
                Signal__c = 'Size', Band_von__c = 0,
                Match_Value__c = 'Technology', Points__c = 10);
            System.assert(false, 'Size row with Match_Value must be refused');
        } catch (Exception e) {
            System.assert(true);
        }
    }

    @isTest
    static void vr_nonSizeRow_validAndInvalid() {
        baseSetup();
        // VALID: Industry with Match_Value, no bands.
        insert new Lead_Score_Config__c(
            Signal__c = 'Industry', Match_Value__c = 'Technology', Points__c = 15);
        // INVALID: Industry without Match_Value.
        try {
            insert new Lead_Score_Config__c(Signal__c = 'Industry', Points__c = 15);
            System.assert(false, 'Industry row without Match_Value must be refused');
        } catch (Exception e) {
            System.assert(e.getMessage().contains('Match-Wert')
                          || e.getMessage().contains('FIELD_CUSTOM_VALIDATION'),
                          'expected the Row_Konsistent refusal, got: '
                              + e.getMessage());
        }
        // INVALID: Industry with a band.
        try {
            insert new Lead_Score_Config__c(
                Signal__c = 'Industry', Match_Value__c = 'Technology',
                Band_von__c = 0, Points__c = 15);
            System.assert(false, 'Industry row with a band must be refused');
        } catch (Exception e) {
            System.assert(true);
        }
    }

    // ----------------------------------------------------------------------
    // T2 (design, ADR-3): the 436-probe form IN THIS ORG — a user whose FLS
    // on the score fields is editable=false (SCRUM516_LeadScore_Read grants
    // read only) saves a lead; the trigger writes the score anyway (Apex DML
    // bypasses FLS) and the save succeeds.
    // ----------------------------------------------------------------------
    @isTest
    static void t2_readOnlyFlsUser_saveWritesScore_noException() {
        baseSetup();
        User u = mkSalesUser('t2');
        giveReadPs(u);
        resetFixtureConfig(); // score fields readable, editable=FALSE; config readable
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-T2', 'Technology', 'Web', 50);
            insert l; // after-insert trigger -> config read -> score DML
            leadId = l.Id;
            // The save must survive; the score must be there afterwards.
        }
        Lead check = requery(leadId);
        System.assertEquals(45, check.Lead_Score__c,
            'T2: the trigger must write the score for a read-only-FLS user');
    }

    // ----------------------------------------------------------------------
    // T4 (design, ADR-6/ADR-8): loadFailed path — a user WITHOUT the Read PS
    // cannot read the config; the lead save still succeeds and NO score is
    // written (visible state, repairable via the Rebuild button).
    // ----------------------------------------------------------------------
    @isTest
    static void t4_loadFailed_userWithoutReadPs_saveSucceeds_noScore() {
        baseSetup();
        User u = mkSalesUser('nf'); // no permission set at all
        resetFixtureConfig(); // config EXISTS; the user just cannot read it
        Id leadId;
        System.runAs(u) {
            Lead l = mkLead('TEST-516-NF', 'Technology', 'Web', 50);
            insert l; // must NOT throw
            leadId = l.Id;
        }
        Lead check = requery(leadId);
        System.assert(check.Lead_Score__c == null,
            'T4: on config load failure no score may be written');
        System.assert(check.Lead_Score_Reason__c == null,
            'T4: on config load failure no reason may be written');
    }
}