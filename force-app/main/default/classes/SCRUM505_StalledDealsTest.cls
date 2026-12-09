/**
 * [SCRUM-505][Developer] Stalled Deals — the behaviour, judged only on fixtures.
 *
 * What is asserted (design §Test plan, one method per PO AC row):
 *   T1/AC5  boundaries: days == limit -> WARNING not stalled; days == 80% ->
 *           warning; days just below -> neither; days > limit -> stalled.
 *   T2/AC2  stage change forward AND backward resets the clock (platform
 *           anchor + trigger reset), even into a stage WITHOUT a limit.
 *   T3/AC3  Won/Lost never carry a flag.
 *   T4/AC4  limit insert/edit/delete recompute the stage's open deals in the
 *           SAME transaction (trigger), duplicate stage rejected, limit
 *           value change on a record recomputes old AND new stage.
 *   T5/AC8  the backfill batch marks a pre-existing aged deal stalled without
 *           any manual action (Test.executeBatch, synchronous).
 *   T6      bulk: 200 open deals in ONE insert (house: separate inserts =
 *           separate trigger invocations), all evaluated in one recompute.
 *   T7      regression 449: after stall-mechanism writes the
 *           Last_User_Change__c anchor did NOT move (319/449 contract broke
 *           once before; the two new checkboxes are not in userEditedRecord's
 *           list). Runs as the test user (admin) — no fixture user needed,
 *           the class carries System.runAs in its other methods (FLS gate).
 *   T8/AC1  Stage_Entry_Since__c: new deal -> CreatedDate; aged deal without
 *           LastStageChangeDate -> the aged CreatedDate; after a stage change
 *           -> LastStageChangeDate; closed -> NULL.
 *
 * Ageing: Test.setCreatedDate on a fixture the test created (house precedent
 * SCRUM477StageDaysReadTest T2 / SCRUM398 / SCRUM424). LastStageChangeDate
 * is not writeable at compile time, so an aged STAGE CHANGE cannot be
 * manufactured — the anchor switch is proven on the formula (T8), the reset
 * on the flags (T2). Expectations are derived from the RECORD
 * (fixture.CreatedDate.date()), never from Datetime.now() (house 493:
 * midnight-straddle red in Prod-Org).
 *
 * Mixed DML house rule (442/467): User + PermissionSetAssignment setup DML
 * strictly first, every business DML/SOQL afterwards inside ONE System.runAs
 * on a fixture user holding both SCRUM-505 Permission Sets (a released PS is
 * assigned, never widened; the fixture user needs read FLS on the flags for
 * the SOQL read-backs and CUD on the limit object for T4).
 *
 * @author developer-agent
 * @date 2026-12-5
 */
@isTest
public class SCRUM505_StalledDealsTest {

    private static final String READ_PS = 'SCRUM505_StalledDeals_Read';
    private static final String LIMIT_PS = 'SCRUM505_StageStallLimit';
    // 459/449 house pattern: trigger/service DML runs in USER mode, so the
    // acting user needs edit FLS on the written flags (measured: "fields
    // being inaccessible on Sobject Opportunity" without it).
    private static final String WRITE_PS = 'SCRUM505_StalledDeals_Write';

    // ---- Setup ---------------------------------------------------------------
    private static User mkOpsUser() {
        // Ops fixture mirrors the PRODUCTION Sales-Ops assignment (S1): limit
        // object CRUD + Read/Write on the flags. The service's explicit DML runs
        // in the acting user's mode (house 459, measured), so without WRITE_PS
        // every recomputeAll/recomputeForStage throws "fields being inaccessible".
        // SCRUM381_LeadFollowUp: T3 sets Loss_Reason__c on a Closed Lost deal (449 ac7).
        // SCRUM459 Read+Write: T3/T8 flip IsClosed (open -> Closed Won), which fires
        // OpportunityFollowupMonitorTrigger -> FollowupMonitoringHandler.recalculate,
        // whose SOQL selects the six 459 fields UNGUARDED (measured run
        // 707WU00001YZEu0: "No such column 'Followup_Required__c'" for a user
        // without the grant). The 459 house tests give their fixture users the
        // same two PSs — mirror that.
        return mkUser('Scr505Ops', 's505ops',
                   new List<String>{ READ_PS, LIMIT_PS, WRITE_PS,
                                     'SCRUM381_LeadFollowUp',
                                     'SCRUM459_FollowupMonitoring_Read',
                                     'SCRUM459_FollowupMonitoring_Write' });
    }

    // T7 needs the 449 Read-PS as well: it reads Last_User_Change__c (foreign
    // custom field) under runAs, and the CI executing user may lack FLS on it.
    // WRITE_PS: T7 calls recomputeAll() under this user.
    private static User mkUserWith449Read() {
        return mkUser('Scr505T7', 's505t7',
                   new List<String>{ READ_PS, LIMIT_PS, WRITE_PS, 'SCRUM449OpportunityRisk' });
    }

    private static User mkUser(String lastName, String alias, List<String> psNames) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = lastName,
            Alias = alias,
            Email = lastName.toLowerCase() + '@example.invalid',
            Username = lastName.toLowerCase() + '-' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert u;
        for (String psName : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assert(ps != null, 'precondition: Permission Set ' + psName + ' is deployed');
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    private static Opportunity mkOpp(String name, String stage) {
        return new Opportunity(
            Name = name,
            StageName = stage,
            Amount = 1000.00,
            CloseDate = Date.today().addDays(25)
        );
    }

    // Age a fixture the test created: noon on the target day (house 493 —
    // never straddle midnight), expectation always read back from the record.
    private static void age(Id oppId, Integer daysAgo) {
        Datetime anchor = (Datetime) Date.today().addDays(-daysAgo);
        anchor = anchor.addHours(12);
        Test.setCreatedDate(oppId, anchor);
    }

    private static Opportunity readBack(Id id) {
        List<Opportunity> rows = [
            SELECT Id, Name, StageName, IsClosed, CreatedDate, LastStageChangeDate,
                   Stage_Entry_Since__c, Is_Stalled__c, Is_Early_Warning__c
            FROM Opportunity
            WHERE Id = :id
        ];
        System.assertEquals(1, rows.size(), 'the fixture must be readable exactly once: ' + id);
        return rows[0];
    }

    private static Stage_Stall_Limit__c mkLimit(String stage, Integer days) {
        return new Stage_Stall_Limit__c(StageName__c = stage, Limit_Days__c = days);
    }

    // ---- T1 / AC5: the boundaries, on one aged fixture per band --------------
    @isTest
    static void boundaries_atLimitWarns_overLimitStalls_belowNeither() {
        User ops = mkOpsUser();
        List<Opportunity> fixtures = new List<Opportunity>{
            mkOpp('TEST-505-T1-over', 'Prospecting'),    // 11 days, limit 10 -> stalled
            mkOpp('TEST-505-T1-at', 'Prospecting'),      // 10 days, limit 10 -> warning
            mkOpp('TEST-505-T1-80', 'Prospecting'),      //  8 days, limit 10 -> warning (80%)
            mkOpp('TEST-505-T1-below', 'Prospecting')    //  7 days, limit 10 -> neither
        };
        System.runAs(ops) {
            insert fixtures;
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Prospecting', 10) };
            age(fixtures[0].Id, 11);
            age(fixtures[1].Id, 10);
            age(fixtures[2].Id, 8);
            age(fixtures[3].Id, 7);

            OpportunityStallService.recomputeAll();

            Opportunity over = readBack(fixtures[0].Id);
            System.assertEquals(true, over.Is_Stalled__c, 'T1: 11 days > limit 10 -> stalled');
            System.assertEquals(false, over.Is_Early_Warning__c, 'T1: stalled is not warning');

            Opportunity at = readBack(fixtures[1].Id);
            System.assertEquals(false, at.Is_Stalled__c, 'T1: days == limit is NOT stalled (strictly over)');
            System.assertEquals(true, at.Is_Early_Warning__c, 'T1: days == limit -> warning (100%)');

            Opportunity w80 = readBack(fixtures[2].Id);
            System.assertEquals(false, w80.Is_Stalled__c, 'T1: 8 days < limit 10 -> not stalled');
            System.assertEquals(true, w80.Is_Early_Warning__c, 'T1: 8 of 10 days = 80% -> warning');

            Opportunity below = readBack(fixtures[3].Id);
            System.assertEquals(false, below.Is_Stalled__c, 'T1: 7 days -> not stalled');
            System.assertEquals(false, below.Is_Early_Warning__c, 'T1: 70% < 80% -> no warning');
        }
    }

    // ---- T2 / AC2: any stage change restarts the clock, forward AND backward --
    @isTest
    static void stageChange_forwardAndBackward_resetsTheFlags() {
        User ops = mkOpsUser();
        Opportunity aged = mkOpp('TEST-505-T2', 'Prospecting');
        System.runAs(ops) {
            insert aged;
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Prospecting', 10) };
            age(aged.Id, 11);
            OpportunityStallService.recomputeAll();
            System.assertEquals(true, readBack(aged.Id).Is_Stalled__c,
                'T2 precondition: the aged deal IS stalled before the move');

            // Forward move into a stage WITHOUT any limit record: without the
            // trigger reset the stale stalled=true would survive until the
            // nightly job — the reset must happen in the update transaction.
            update new Opportunity(Id = aged.Id, StageName = 'Needs Analysis');
            Opportunity fwd = readBack(aged.Id);
            System.assertEquals('Needs Analysis', fwd.StageName, 'T2 precondition: stage moved forward');
            System.assertNotEquals(null, fwd.LastStageChangeDate,
                'T2: the platform re-anchored LastStageChangeDate on the move');
            System.assertEquals(false, fwd.Is_Stalled__c, 'T2: forward move resets stalled');
            System.assertEquals(false, fwd.Is_Early_Warning__c, 'T2: forward move resets warning');

            // Backward move — also a move (PO requirement).
            update new Opportunity(Id = aged.Id, StageName = 'Prospecting');
            Opportunity back = readBack(aged.Id);
            System.assertEquals('Prospecting', back.StageName, 'T2 precondition: stage moved back');
            System.assertEquals(false, back.Is_Stalled__c,
                'T2: backward move resets too — even though Prospecting HAS a limit, '
                + 'the new anchor makes days = 0');
        }
    }

    // ---- T3 / AC3: Won/Lost never carry a flag --------------------------------
    @isTest
    static void closedDeals_neverCarryAFlag() {
        User ops = mkOpsUser();
        // NOTE: no limit records on the closed stages — StageName__c only offers
        // the 8 OPEN picklist values, 'Closed Won'/'Closed Lost' are not valid
        // there (and recomputeAll filters IsClosed=false, so closed records are
        // invisible to the service BY CONSTRUCTION). The proof is the transition.
        Opportunity won = mkOpp('TEST-505-T3-won', 'Closed Won');
        Opportunity lost = mkOpp('TEST-505-T3-lost', 'Closed Lost');
        lost.Loss_Reason__c = 'KeinBudget'; // house 482-T4: keeps the 461 competitor rule quiet
        System.runAs(ops) {
            insert new List<Opportunity>{ won, lost };

            Opportunity open = mkOpp('TEST-505-T3-open', 'Prospecting');
            insert open;
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Prospecting', 10) };
            age(open.Id, 11);
            OpportunityStallService.recomputeAll();
            System.assertEquals(true, readBack(open.Id).Is_Stalled__c,
                'T3 precondition: the open deal is stalled before it closes');

            update new Opportunity(Id = open.Id, StageName = 'Closed Won');
            Opportunity closed = readBack(open.Id);
            System.assertEquals(true, closed.IsClosed, 'T3 precondition: the deal really closed');
            System.assertEquals(false, closed.Is_Stalled__c, 'T3: a Won deal never carries stalled');
            System.assertEquals(false, closed.Is_Early_Warning__c, 'T3: a Won deal never carries warning');
            System.assertEquals(null, closed.Stage_Entry_Since__c,
                'T3: the timestamp formula goes NULL with the day counter (477-consistent)');

            Opportunity wonBack = readBack(won.Id);
            System.assertEquals(false, wonBack.Is_Stalled__c, 'T3: a pre-closed Won fixture carries no flag');
            Opportunity lostBack = readBack(lost.Id);
            System.assertEquals(false, lostBack.Is_Stalled__c, 'T3: a pre-closed Lost fixture carries no flag');
        }
    }

    // ---- T4 / AC4: limit changes apply immediately, duplicates rejected -------
    @isTest
    static void limitChanges_applyImmediately_andDuplicatesAreRejected() {
        User ops = mkOpsUser();
        Opportunity aged = mkOpp('TEST-505-T4', 'Negotiation/Review');
        System.runAs(ops) {
            insert aged;
            age(aged.Id, 11);

            // INSERT: the after-insert trigger recomputes the stage in the
            // same transaction — no manual service call (AC4 "immediately").
            // Variable named limitRec: 'limit' is a RESERVED Apex identifier.
            Stage_Stall_Limit__c limitRec = mkLimit('Negotiation/Review', 10);
            insert limitRec;
            System.assertEquals(true, readBack(aged.Id).Is_Stalled__c,
                'T4: creating the limit marks the aged deal stalled immediately');

            // EDIT: raising the limit above the days clears the flag just as
            // immediately (11 days vs limit 20 -> neither band).
            limitRec.Limit_Days__c = 20;
            update limitRec;
            Opportunity afterEdit = readBack(aged.Id);
            System.assertEquals(false, afterEdit.Is_Stalled__c,
                'T4: editing the limit to 20 days clears stalled immediately');
            System.assertEquals(false, afterEdit.Is_Early_Warning__c,
                'T4: 11 of 20 days is below 80% -> no warning');

            // STAGE VALUE CHANGE on the limit record: old AND new stage recompute.
            limitRec.StageName__c = 'Proposal/Price Quote';
            update limitRec;
            Opportunity afterMove = readBack(aged.Id);
            System.assertEquals(false, afterMove.Is_Stalled__c,
                'T4: moving the limit to another stage clears the old stage (recomputed)');

            // DELETE: the stage loses its limit -> not evaluated -> flags false.
            delete limitRec;
            System.assertEquals(false, readBack(aged.Id).Is_Stalled__c,
                'T4: deleting the limit leaves the stage unevaluated (PO: no implicit default)');

            // DUPLICATE GUARD: a second record for the same stage is rejected.
            insert mkLimit('Prospecting', 5);
            try {
                insert mkLimit('Prospecting', 7);
                System.assert(false, 'T4: a duplicate StageName__c must be rejected by the trigger');
            } catch (DmlException e) {
                System.assert(
                    e.getMessage().contains('bereits ein Stall-Limit'),
                    'T4: the duplicate guard message must surface, got: ' + e.getMessage());
            }
        }
    }

    // ---- T5 / AC8: the backfill batch marks the pre-existing stock ------------
    @isTest
    static void backfillBatch_marksPreExistingAgedDeals() {
        User ops = mkOpsUser();
        Opportunity preExisting = mkOpp('TEST-505-T5-pre', 'Qualification');
        System.runAs(ops) {
            insert preExisting;
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Qualification', 14) };
            age(preExisting.Id, 30); // the "existed before the rollout" deal
            System.assertEquals(false, readBack(preExisting.Id).Is_Stalled__c,
                'T5 precondition: nothing is marked before the backfill runs');

            // The ONE-TIME backfill (Org-Setup S3), synchronously in the test:
            // Database.executeBatch + Test.stopTest runs the batch to completion
            // (there is NO Test.executeBatch method — measured compile error).
            // Test.startTest() first is mandatory: stopTest() without it throws
            // "System.FinalException: Testing has not started" (measured).
            Test.startTest();
            Database.executeBatch(new OpportunityStallBatch());
            Test.stopTest();

            Opportunity marked = readBack(preExisting.Id);
            System.assertEquals(true, marked.Is_Stalled__c,
                'T5/AC8: the batch marks a 30-day-old open deal (limit 14) stalled without manual action');
            System.assertNotEquals(null, marked.Stage_Entry_Since__c,
                'T5/AC8: the pre-existing deal carries the fallback timestamp from day one');
        }
    }

    // ---- T6: bulk 200 in ONE insert, one recompute -----------------------------
    @isTest
    static void bulk200_allEvaluatedInOneRecompute() {
        User ops = mkOpsUser();
        List<Opportunity> swarm = new List<Opportunity>();
        for (Integer i = 0; i < 200; i++) {
            swarm.add(mkOpp('TEST-505-T6-' + i, 'Value Proposition'));
        }
        System.runAs(ops) {
            insert swarm; // ONE statement: one trigger invocation (house bulk rule)
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Value Proposition', 10) };
            for (Opportunity o : swarm) {
                age(o.Id, 11);
            }

            Integer saved = OpportunityStallService.recomputeAll();
            System.assertEquals(200, saved, 'T6: all 200 aged fixtures were re-evaluated and saved');

            List<Opportunity> stalled = [
                SELECT Id FROM Opportunity
                WHERE Is_Stalled__c = true AND StageName = 'Value Proposition'
            ];
            System.assertEquals(200, stalled.size(), 'T6: every aged deal of the stage is marked stalled');
        }
    }

    // ---- T7: regression 449 — stall writes must not move the anchor -----------
    @isTest
    static void stallWrites_doNotMoveTheScrum449Anchor() {
        // The fixture user holds the 449 Read-PS as well: Last_User_Change__c
        // is a foreign custom field, and the CI executing user may lack FLS on
        // NEW fields (house runas_luecke, CI #367) — every read of a new field
        // runs under a user the test assigned the PS to. The assertion is about
        // the ANCHOR VALUE, not about FLS.
        User ops = mkUserWith449Read();
        System.runAs(ops) {
            Opportunity o = mkOpp('TEST-505-T7', 'Proposal/Price Quote');
            insert o;
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Proposal/Price Quote', 10) };
            age(o.Id, 11);

            List<Opportunity> before = [
                SELECT Id, Last_User_Change__c, Is_Stalled__c
                FROM Opportunity WHERE Id = :o.Id
            ];
            System.assertNotEquals(null, before[0].Last_User_Change__c,
                'T7 precondition: the 449 mechanism seeded the anchor on insert');

            OpportunityStallService.recomputeAll();

            List<Opportunity> after = [
                SELECT Id, Last_User_Change__c, Is_Stalled__c
                FROM Opportunity WHERE Id = :o.Id
            ];
            System.assertEquals(true, after[0].Is_Stalled__c, 'T7: the stall write really happened');
            System.assertEquals(
                before[0].Last_User_Change__c, after[0].Last_User_Change__c,
                'T7: the SCRUM-449 anchor did NOT move — the two new checkboxes are not '
                + 'members of userEditedRecord(), so a stall write is not a user change');
        }
    }

    // ---- T8 / AC1: the visible timestamp follows the 477 anchor ---------------
    @isTest
    static void stageEntrySince_mirrorsThe477Anchor() {
        User ops = mkOpsUser();
        Opportunity fresh = mkOpp('TEST-505-T8-fresh', 'Prospecting');
        Opportunity aged = mkOpp('TEST-505-T8-aged', 'Prospecting');
        System.runAs(ops) {
            insert new List<Opportunity>{ fresh, aged };
            age(aged.Id, 40);

            Opportunity freshRow = readBack(fresh.Id);
            // DB-side CreatedDate: the in-memory `fresh` never gets one back
            // (house 477-T2 — expectation always from the record).
            System.assertEquals(freshRow.CreatedDate, freshRow.Stage_Entry_Since__c,
                'T8: a new open deal shows its CreatedDate as the stage-entry timestamp');

            Opportunity agedRow = readBack(aged.Id);
            // Compare against the DB-side CreatedDate of the AGED record — the
            // in-memory `aged.CreatedDate` still carries the pre-backdate value
            // (house 477-T2: expectation always from the record).
            System.assertEquals(agedRow.CreatedDate, agedRow.Stage_Entry_Since__c,
                'T8: an aged deal WITHOUT LastStageChangeDate falls back to its (aged) CreatedDate — '
                + 'the 85-of-104 case (AC8)');
            Integer agedDays = agedRow.CreatedDate.date().daysBetween(Date.today());
            System.assertEquals(40, agedDays,
                'T8 precondition: the fixture really is 40 days old, derived from the record');

            update new Opportunity(Id = aged.Id, StageName = 'Qualification');
            Opportunity moved = readBack(aged.Id);
            System.assertEquals(moved.LastStageChangeDate, moved.Stage_Entry_Since__c,
                'T8: after a stage change the timestamp is the NEW LastStageChangeDate — '
                + 'the displayed timestamp and the 477 day counter can never disagree');

            update new Opportunity(Id = aged.Id, StageName = 'Closed Won');
            Opportunity closed = readBack(aged.Id);
            System.assertEquals(null, closed.Stage_Entry_Since__c,
                'T8: a closed deal shows no timestamp (consistent with the 477 day counter)');
        }
    }

    // ---- T9 / S4 coverage gate: the scheduler body actually recomputes -------
    @isTest
    static void schedulerExecute_runsTheNightlyRecompute() {
        // Review blocker (PR #234, run 47525061839): OpportunityStallScheduler
        // had 0 % coverage — the smoke gate demands >=75 % per class. The
        // architect approved the minimal form; house-319 (System.schedule inside
        // startTest/stopTest) was the alternative. execute(null) IS the whole
        // class body, so this covers it completely.
        User ops = mkOpsUser();
        Opportunity o = mkOpp('TEST-505-T9', 'Prospecting');
        System.runAs(ops) {
            insert o;
            // Limit seeded after the deal: the insert-time compute saw days = 0
            // -> flag false. The calendar then moves — only the nightly job
            // (S4) can notice a deal that crossed its limit without an edit.
            insert new List<Stage_Stall_Limit__c>{ mkLimit('Prospecting', 10) };
            System.assertEquals(false, readBack(o.Id).Is_Stalled__c,
                'T9 precondition: a fresh deal is not stalled (days = 0)');

            age(o.Id, 11);

            new OpportunityStallScheduler().execute(null);

            System.assertEquals(true, readBack(o.Id).Is_Stalled__c,
                'T9: the scheduler execution flips the flag — 11 days > 10 limit');
        }
    }

    // ---- T10 / SCRUM-517 P2 (ADR-2): the limit editor WITHOUT flag FLS -------
    @isTest
    static void scrum517_limitEditorWithoutFlagFls_saveSucceeds_marksUpdated() {
        // The measured wall (505/PR#234): recomputeForStage SELECTed the flag
        // columns in the EDITOR's user context -> "No such column 'Is_Stalled__c'".
        // SCRUM-517 ADR-2: the recompute now runs in SYSTEM_MODE (query+DML),
        // so an editor holding ONLY the limit PS saves without an exception and
        // the marks still update. The read-back happens under a Read-PS holder
        // because the editor itself cannot see the flag fields.
        User editor = mkUser('Scr517Ed', 's517ed', new List<String>{ LIMIT_PS });
        User reader = mkUser('Scr517Rd', 's517rd', new List<String>{ READ_PS });
        Opportunity aged = mkOpp('TEST-517-T10', 'Prospecting');
        System.runAs(editor) {
            insert aged;
            age(aged.Id, 11);
            // The limit save must not throw — that IS the test.
            insert mkLimit('Prospecting', 10);
        }
        System.runAs(reader) {
            System.assertEquals(true, readBack(aged.Id).Is_Stalled__c,
                'T10/517: limit editor without flag FLS — save succeeded and the '
                + 'aged deal is marked stalled (SYSTEM_MODE recompute)');
        }
    }
}
