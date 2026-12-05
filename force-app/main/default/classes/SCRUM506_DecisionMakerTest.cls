/**
 * [SCRUM-506][Developer] Decision Maker — the behaviour, judged only on fixtures.
 *
 * What is asserted (design §Test plan, one method per PO AC row):
 *   T1/AC2  gate blocks a late-stage move without a DM; the German message
 *           states WHY (threshold + start stage) and WHAT TO DO (record a
 *           contact with role "Decision Maker" first).
 *   T2/AC3  boundaries: Amount == threshold -> gated; threshold - 0.01 -> NOT
 *           gated; Amount null -> NOT gated; stage below start -> NOT gated;
 *           no rule record -> NOT gated (gate off).
 *   T3/AC4  DM OCR present -> the same stage change succeeds; role changed
 *           away -> blocked again. Names field lists ALL DMs, sorted (AC1).
 *   T4/ADR7 insert DIRECTLY into a late stage above threshold is gated too.
 *   T5/AC10 closing is never gated and resets all three flags; reopening
 *           recomputes.
 *   T6/AC6  removing the DM OCR marks the deal (Missing true, Has false)
 *           WITHOUT pushing the stage back; the OCR trigger enqueues exactly
 *           ONE job (wiring counter — queueables do not run in tests).
 *   T7/AC5  a Sales-Ops threshold edit applies IMMEDIATELY to all open deals
 *           (config-trigger recompute in the same transaction chain).
 *   T8     singleton guard: a second rule record is rejected (German message).
 *   T9/AC9 the backfill batch (Database.executeBatch, synchronous in tests)
 *           gives aged fixtures their true decision-maker status.
 *   T10    bulk: 200 deals in ONE insert (house: separate inserts = separate
 *          trigger invocations) all evaluated; recomputeAllOpen spends 3 SOQL
 *          (config + opps + DM OCRs), never per record.
 *   T11    regression 449: flag writes must NOT move the Last_User_Change__c
 *          anchor (the three new fields are not members of userEditedRecord();
 *          that contract broke once before, 319/449 — 505 T7 guards the same).
 *
 * Mixed DML house rule (442/467): User + PermissionSetAssignment setup DML
 * strictly first, every business DML/SOQL afterwards inside ONE System.runAs
 * on a fixture user holding the 506 PSs plus the foreign PSs the Opportunity
 * triggers read unguarded (381/459/449 — measured, see SCRUM505 tests).
 * The service's static rule cache persists across test methods in one run —
 * every method starts with DecisionMakerService.clearCache().
 *
 * Ageing: Test.setCreatedDate on a fixture the test created (house precedent
 * 477/505), expectation always read back from the record (house 493).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
public class SCRUM506_DecisionMakerTest {

    private static final String READ_PS = 'SCRUM506_DecisionMaker_Read';
    private static final String RULE_PS = 'SCRUM506_DecisionMaker_Rule';
    // 459/449 house pattern: service/trigger DML runs in USER mode, so the
    // acting user needs edit FLS on the written flags (measured: "fields
    // being inaccessible on Sobject Opportunity" without it).
    private static final String WRITE_PS = 'SCRUM506_DecisionMaker_Write';

    // ---- Setup ---------------------------------------------------------------
    private static User mkOpsUser() {
        // Mirrors the PRODUCTION Sales-Ops assignment (S1): rule object CRUD +
        // Read/Write on the flags. The 381/459 grants are foreign-ticket
        // necessities: OpportunityFollowupMonitorTrigger SOQLs the six 459
        // fields UNGUARDED (measured run 707WU00001YZEu0), and 505's fixture
        // users carried them for the same reason. 449: T11 reads the anchor.
        return mkUser('Scr506Ops', 's506ops',
                   new List<String>{ READ_PS, RULE_PS, WRITE_PS,
                                     'SCRUM381_LeadFollowUp',
                                     'SCRUM459_FollowupMonitoring_Read',
                                     'SCRUM459_FollowupMonitoring_Write',
                                     'SCRUM449OpportunityRisk' });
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

    private static Decision_Maker_Rule__c mkRule(Decimal threshold, String startStage) {
        return new Decision_Maker_Rule__c(
            Amount_Threshold__c = threshold,
            Start_Stage__c = startStage
        );
    }

    private static Opportunity mkOpp(String name, String stage, Decimal amount) {
        return new Opportunity(
            Name = name,
            StageName = stage,
            Amount = amount,
            CloseDate = Date.today().addDays(25)
        );
    }

    // Fixture contacts WITHOUT AccountId on purpose: ContactLeftGuardTrigger's
    // account recompute (SCRUM453 handler) only fires for contacts with an
    // Account, and the handler then reads 453 custom fields unguarded.
    private static Contact mkContact(String tag) {
        return new Contact(LastName = 'Decisionmaker ' + tag);
    }

    private static Opportunity readBack(Id id) {
        List<Opportunity> found = [
            SELECT Id, StageName, IsClosed, Amount,
                   Has_Decision_Maker__c, Decision_Maker_Names__c, Is_Decision_Maker_Missing__c
            FROM Opportunity WHERE Id = :id
        ];
        System.assertEquals(1, found.size(), 'fixture row exists');
        return found[0];
    }

    private static void age(Id oppId, Integer daysAgo) {
        Datetime anchor = ((Datetime) Date.today().addDays(-daysAgo)).addHours(12);
        Test.setCreatedDate(oppId, anchor);
    }

    private static Boolean updateThrows(Opportunity o) {
        try {
            update o;
            return false;
        } catch (DmlException e) {
            return true;
        }
    }

    // ---- T1/AC2: the gate blocks, and says why + what to do --------------------
    @isTest
    static void gate_blocksLateStageWithoutDm_withGermanMessage() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity o = mkOpp('TEST-506-T1', 'Proposal/Price Quote', 1000);
            insert o;

            o.StageName = 'Negotiation/Review';
            Boolean threw = false;
            String msg = '';
            try {
                update o;
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assertEquals(true, threw,
                'T1/AC2: a deal above the threshold moving into a late stage without a DM is blocked');
            System.assert(msg.contains('Decision Maker'),
                'T1/AC2: the message names the missing role — got: ' + msg);
            System.assert(msg.contains('1000'),
                'T1/AC2: the message states the configured threshold — got: ' + msg);
            System.assert(msg.contains('Negotiation/Review'),
                'T1/AC2: the message states the configured start stage — got: ' + msg);

            Opportunity reloaded = readBack(o.Id);
            System.assertEquals('Proposal/Price Quote', reloaded.StageName,
                'T1: the blocked record was not saved');
        }
    }

    // ---- T2/AC3: the boundaries -------------------------------------------------
    @isTest
    static void gate_boundaries_atAndBelowThreshold_belowStartStage_noRule() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');

            // Amount == threshold -> gated (">= threshold")
            Opportunity a = mkOpp('TEST-506-T2a', 'Proposal/Price Quote', 1000);
            insert a;
            a.StageName = 'Negotiation/Review';
            System.assertEquals(true, updateThrows(a),
                'T2/AC3: Amount AT the threshold IS covered by the rule');

            // Amount == threshold - 0.01 -> NOT gated
            Opportunity b = mkOpp('TEST-506-T2b', 'Proposal/Price Quote', 999.99);
            insert b;
            b.StageName = 'Negotiation/Review';
            update b;
            System.assertEquals('Negotiation/Review', readBack(b.Id).StageName,
                'T2/AC3: just below the threshold the move is allowed');

            // Amount null -> NOT gated (null is treated as below threshold)
            Opportunity c = mkOpp('TEST-506-T2c', 'Proposal/Price Quote', null);
            insert c;
            c.StageName = 'Negotiation/Review';
            update c;
            System.assertEquals('Negotiation/Review', readBack(c.Id).StageName,
                'T2/AC3: a deal without an amount is never gated');

            // Stage BELOW the start -> NOT gated (index 4 < 7)
            Opportunity d = mkOpp('TEST-506-T2d', 'Prospecting', 5000);
            insert d;
            d.StageName = 'Id. Decision Makers';
            update d;
            System.assertEquals('Id. Decision Makers', readBack(d.Id).StageName,
                'T2/AC3: a stage below the configured start is not evaluated');

            // No rule record -> gate off entirely. The static rule cache lives
            // across DML statements in one test method (production: one
            // transaction per DML statement, cache is per-transaction) — it
            // MUST be cleared or the deleted rule stays "alive" in the cache.
            delete [SELECT Id FROM Decision_Maker_Rule__c];
            DecisionMakerService.clearCache();
            Opportunity e = mkOpp('TEST-506-T2e', 'Proposal/Price Quote', 5000);
            insert e;
            e.StageName = 'Negotiation/Review';
            update e;
            System.assertEquals('Negotiation/Review', readBack(e.Id).StageName,
                'T2/AC3: without a rule record nothing is gated');
        }
    }

    // ---- T3/AC4 + AC1: allowed with a DM; blocked again when the role changes ---
    @isTest
    static void withDmOcr_theMoveSucceeds_roleChangedAway_blocksAgain_namesSorted() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity o = mkOpp('TEST-506-T3', 'Proposal/Price Quote', 2000);
            insert o;

            Contact zeta = mkContact('Zeta');
            Contact alpha = mkContact('Alpha');
            insert new List<Contact>{ zeta, alpha };
            insert new List<OpportunityContactRole>{
                new OpportunityContactRole(
                    OpportunityId = o.Id, ContactId = zeta.Id, Role = 'Decision Maker'),
                new OpportunityContactRole(
                    OpportunityId = o.Id, ContactId = alpha.Id, Role = 'Decision Maker')
            };
            // Queueables do not run in tests — the synchronous service call is
            // the P2 job body, exercised exactly as the queueable would run it.
            DecisionMakerService.recomputeForOppIds(new Set<Id>{ o.Id });

            Opportunity withDm = readBack(o.Id);
            System.assertEquals(true, withDm.Has_Decision_Maker__c,
                'T3/AC1: the deal shows a recorded decision maker');
            System.assertEquals('Decisionmaker Alpha; Decisionmaker Zeta',
                withDm.Decision_Maker_Names__c,
                'T3/AC1: ALL decision maker names, sorted alphabetically');

            o.StageName = 'Negotiation/Review';
            update o; // allowed — AC4
            System.assertEquals('Negotiation/Review', readBack(o.Id).StageName,
                'T3/AC4: with a DM recorded the late-stage move succeeds');

            // Role changed away -> the gate blocks again (live OCR check, ADR-5).
            // BOTH DM OCRs must change — a LIMIT-1 change would leave one DM
            // behind and has stays true (my own first-run bug, measured).
            List<OpportunityContactRole> dms = [
                SELECT Id, Role FROM OpportunityContactRole
                WHERE OpportunityId = :o.Id AND Role = 'Decision Maker'
            ];
            System.assertEquals(2, dms.size(),
                'T3 precondition: both DM OCRs are found before the role change');
            for (OpportunityContactRole d : dms) {
                d.Role = 'Other';
            }
            update dms;
            // Prove the role change really landed before judging the recompute.
            List<OpportunityContactRole> ocrAfter = [
                SELECT Id, Role FROM OpportunityContactRole
                WHERE OpportunityId = :o.Id AND Role = 'Decision Maker'
            ];
            System.assertEquals(0, ocrAfter.size(),
                'T3 precondition: no DM-role OCR is left in the DB');
            Integer saved = DecisionMakerService.recomputeForOppIds(new Set<Id>{ o.Id });
            System.assertEquals(1, saved,
                'T3: the recompute saved exactly the one deal whose flags changed');
            System.assertEquals(false, readBack(o.Id).Has_Decision_Maker__c,
                'T3: after the role change the flag is false again');

            o.StageName = 'Proposal/Price Quote';
            update o; // step back so the next move is a transition again
            o.StageName = 'Negotiation/Review';
            System.assertEquals(true, updateThrows(o),
                'T3/AC4: with the role changed away the same move is blocked again');
        }
    }

    // ---- T4/ADR-7: insert DIRECTLY into a late stage is gated -------------------
    @isTest
    static void insertDirectlyIntoLateStage_aboveThreshold_isGated() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');

            Opportunity late = mkOpp('TEST-506-T4-late', 'Negotiation/Review', 1500);
            Boolean threw = false;
            try {
                insert late;
            } catch (DmlException e) {
                threw = true;
            }
            System.assertEquals(true, threw,
                'T4/ADR-7: a deal created directly into a late stage above the threshold is gated');

            // Control: the same amount at an early stage is fine
            Opportunity early = mkOpp('TEST-506-T4-early', 'Proposal/Price Quote', 1500);
            insert early;
            System.assertEquals('Proposal/Price Quote', readBack(early.Id).StageName,
                'T4 control: below the start stage the insert succeeds');
        }
    }

    // ---- T5/AC10: closing is never gated; flags reset; reopening recomputes ------
    @isTest
    static void closing_isNeverGated_resetsFlags_reopenRecomputes() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity o = mkOpp('TEST-506-T5', 'Proposal/Price Quote', 5000);
            insert o;
            System.assertEquals(true, readBack(o.Id).Is_Decision_Maker_Missing__c,
                'T5 precondition: above threshold without a DM the deal is marked missing');

            o.StageName = 'Closed Won';
            update o; // succeeds — closing is NEVER gated (AC10)
            Opportunity closed = readBack(o.Id);
            System.assertEquals(true, closed.IsClosed, 'T5: the deal closed');
            System.assertEquals(false, closed.Has_Decision_Maker__c,
                'T5/AC10: a closed deal carries no flags');
            System.assertEquals(null, closed.Decision_Maker_Names__c,
                'T5/AC10: names blank on a closed deal (the platform stores a cleared '
                + 'text field as null — measured, computeFlags returns null for that reason)');
            System.assertEquals(false, closed.Is_Decision_Maker_Missing__c,
                'T5/AC10: no missing-mark on a closed deal');

            o.StageName = 'Proposal/Price Quote';
            update o; // reopen into an early stage — not gated (index 6 < 7)
            Opportunity reopened = readBack(o.Id);
            System.assertEquals(false, reopened.IsClosed, 'T5: the deal reopened');
            System.assertEquals(true, reopened.Is_Decision_Maker_Missing__c,
                'T5: reopening recomputes — the deal is missing a DM again');
        }
    }

    // ---- T6/AC6: removal marks, no pushback; ONE job enqueued (wiring) ------------
    @isTest
    static void removal_marksWithoutPushback_andEnqueuesExactlyOneJob() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity o = mkOpp('TEST-506-T6', 'Proposal/Price Quote', 5000);
            insert o;
            Contact boss = mkContact('Boss');
            insert boss;
            OpportunityContactRole ocr = new OpportunityContactRole(
                OpportunityId = o.Id, ContactId = boss.Id, Role = 'Decision Maker');
            insert ocr;
            DecisionMakerService.recomputeForOppIds(new Set<Id>{ o.Id });

            o.StageName = 'Negotiation/Review';
            update o; // allowed — DM present
            System.assertEquals('Negotiation/Review', readBack(o.Id).StageName,
                'T6 precondition: the deal sits in the late stage WITH a DM');

            // The rep removes the DM OCR — wiring: exactly ONE job enqueued.
            DecisionMakerService.clearCache();
            delete ocr;
            System.assertEquals(1, DecisionMakerService.enqueueCalls,
                'T6: the OCR trigger enqueued exactly one recompute job');

            // Queueables do not run in tests — the synchronous call IS the job.
            DecisionMakerService.recomputeForOppIds(new Set<Id>{ o.Id });
            Opportunity after = readBack(o.Id);
            System.assertEquals(false, after.Has_Decision_Maker__c,
                'T6/AC6: after removal the deal has no decision maker');
            System.assertEquals(true, after.Is_Decision_Maker_Missing__c,
                'T6/AC6: the deal is visibly marked as missing');
            System.assertEquals('Negotiation/Review', after.StageName,
                'T6/AC6: the stage was NOT pushed back');
        }
    }

    // ---- T7/AC5: a threshold edit applies immediately (config trigger, P3) -------
    @isTest
    static void configEdit_recomputesAllOpenDealsImmediately() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity o = mkOpp('TEST-506-T7', 'Proposal/Price Quote', 2000);
            insert o;
            System.assertEquals(true, readBack(o.Id).Is_Decision_Maker_Missing__c,
                'T7 precondition: 2000 >= 1000 and no DM -> missing');

            // Sales-Ops raises the threshold above the amount — no IT, no deploy.
            Decision_Maker_Rule__c r = [
                SELECT Id, Amount_Threshold__c FROM Decision_Maker_Rule__c LIMIT 1
            ];
            DecisionMakerService.clearCache(); // the transaction must load the NEW value
            r.Amount_Threshold__c = 5000;
            update r; // after-trigger -> recomputeAllOpen() in this same chain

            System.assertEquals(false, readBack(o.Id).Is_Decision_Maker_Missing__c,
                'T7/AC5: the threshold edit applied immediately to the open deal');
        }
    }

    // ---- T8: singleton guard ------------------------------------------------------
    @isTest
    static void secondRuleRecord_isRejected() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');

            Boolean threw = false;
            String msg = '';
            try {
                insert mkRule(2000, 'Proposal/Price Quote');
            } catch (DmlException e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assertEquals(true, threw,
                'T8: a second rule record is rejected — there is exactly one');
            System.assert(msg.contains('genau eine'),
                'T8: the German singleton message — got: ' + msg);
        }
    }

    // ---- T9/AC9: the backfill batch gives aged fixtures their true status ---------
    @isTest
    static void backfillBatch_agedFixtures_getTrueDecisionMakerStatus() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity noDm = mkOpp('TEST-506-T9-nodm', 'Proposal/Price Quote', 3000);
            insert noDm;
            age(noDm.Id, 30);
            Opportunity withDm = mkOpp('TEST-506-T9-dm', 'Proposal/Price Quote', 4000);
            insert withDm;
            age(withDm.Id, 30);
            Contact c = mkContact('Old');
            insert c;
            insert new OpportunityContactRole(
                OpportunityId = withDm.Id, ContactId = c.Id, Role = 'Decision Maker');
            // Reset both deals to the uncomputed state the batch must fix:
            update new List<Opportunity>{
                new Opportunity(Id = noDm.Id, Is_Decision_Maker_Missing__c = false,
                                Has_Decision_Maker__c = false),
                new Opportunity(Id = withDm.Id, Is_Decision_Maker_Missing__c = false,
                                Has_Decision_Maker__c = false,
                                Decision_Maker_Names__c = '')
            };

            Test.startTest();
            Database.executeBatch(new DecisionMakerBackfillBatch());
            Test.stopTest();

            Opportunity r1 = readBack(noDm.Id);
            System.assertEquals(false, r1.Has_Decision_Maker__c,
                'T9/AC9: the aged deal without a DM reads Has=false');
            System.assertEquals(true, r1.Is_Decision_Maker_Missing__c,
                'T9/AC9: ... and is marked missing');
            Opportunity r2 = readBack(withDm.Id);
            System.assertEquals(true, r2.Has_Decision_Maker__c,
                'T9/AC9: the aged deal WITH a DM OCR reads Has=true');
            System.assertEquals('Decisionmaker Old', r2.Decision_Maker_Names__c,
                'T9/AC9: ... and its name is the contact');
        }
    }

    // ---- T10: bulk — one insert, all evaluated, SOQL stays flat --------------------
    @isTest
    static void bulk_200Deals_oneInsert_allEvaluated_soqlFlat() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser();
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            List<Opportunity> batch = new List<Opportunity>();
            for (Integer i = 0; i < 200; i++) {
                batch.add(mkOpp('TEST-506-T10-' + i, 'Prospecting', 2000));
            }
            // No startTest window: 200 records are far below the limits, and a
            // SECOND window after this one was rejected with "Testing already
            // started" (measured, validate run 0AfWU00000dhcWc0AI) — the Limits
            // delta below works without any window.
            insert batch; // ONE insert = ONE trigger invocation (house bulk rule)

            Integer missingCount = [
                SELECT COUNT() FROM Opportunity
                WHERE Is_Decision_Maker_Missing__c = true
                  AND Name LIKE 'TEST-506-T10-%'
            ];
            System.assertEquals(200, missingCount,
                'T10: all 200 deals of the ONE bulk insert are evaluated (P1, in-memory)');

            // Governor design claim: recomputeAllOpen = config + opps + DM OCRs
            // = 3 SOQL, independent of the record count. Measured as a Limits
            // delta WITHOUT a second startTest window (the platform rejected
            // "Testing already started" for the nested pair — measured).
            // Idempotency: the bulk insert already set the flags, so a fresh
            // recompute saves 0.
            DecisionMakerService.clearCache();
            Integer q0 = Limits.getQueries();
            Integer saved = DecisionMakerService.recomputeAllOpen();
            Integer qUsed = Limits.getQueries() - q0;
            System.assertEquals(true, qUsed <= 4,
                'T10: recomputeAllOpen spent ' + qUsed + ' SOQL for 200 records — '
                + 'the design claims 3 (config cached read + 2 scope queries), never per record');
            System.assertEquals(0, saved,
                'T10: idempotent — the flags are already correct after the bulk insert, '
                + 'so the recompute finds nothing dirty');
        }
    }

    // ---- T11: regression 449 — flag writes do not move the anchor ------------------
    @isTest
    static void flagWrites_doNotMoveTheScrum449Anchor() {
        DecisionMakerService.clearCache();
        User ops = mkOpsUser(); // holds SCRUM449OpportunityRisk for the anchor read
        System.runAs(ops) {
            insert mkRule(1000, 'Negotiation/Review');
            Opportunity o = mkOpp('TEST-506-T11', 'Proposal/Price Quote', 2000);
            insert o;
            Contact c = mkContact('Anchor');
            insert c;
            insert new OpportunityContactRole(
                OpportunityId = o.Id, ContactId = c.Id, Role = 'Decision Maker');

            List<Opportunity> before = [
                SELECT Id, Last_User_Change__c, Has_Decision_Maker__c
                FROM Opportunity WHERE Id = :o.Id
            ];
            System.assertNotEquals(null, before[0].Last_User_Change__c,
                'T11 precondition: the 449 mechanism seeded the anchor on insert');

            DecisionMakerService.recomputeForOppIds(new Set<Id>{ o.Id });

            List<Opportunity> after = [
                SELECT Id, Last_User_Change__c, Has_Decision_Maker__c
                FROM Opportunity WHERE Id = :o.Id
            ];
            System.assertEquals(true, after[0].Has_Decision_Maker__c,
                'T11: the flag write really happened');
            System.assertEquals(
                before[0].Last_User_Change__c, after[0].Last_User_Change__c,
                'T11: the SCRUM-449 anchor did NOT move — the three new fields are not '
                + 'members of userEditedRecord(), so a decision-maker write is not a user change');
        }
    }
}