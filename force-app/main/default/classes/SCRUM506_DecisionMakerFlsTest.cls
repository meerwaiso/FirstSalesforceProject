/**
 * [SCRUM-506][Developer] Decision Maker — the permission boundary, on its own users.
 * Shape = SCRUM505_StalledDealsFlsTest (482/505): users created by the test,
 * each Permission Set assigned only to a user the test created, no Profile edit.
 *
 * What is asserted (design §Test plan, FLS class + mandatory probe):
 *   F0  THE MANDATORY PROBE (first method, design ADR-6/P2): runAs(rep WITHOUT
 *       the Write PS) records a DM OCR -> no FLS exception in the synchronous
 *       path and exactly ONE recompute job enqueued (wiring counter). Queueables
 *       do not run in test context — the live proof of the system-context flag
 *       write is the Org-Setup S1/S3 read-back (a rep without Write-PS sees
 *       Has_Decision_Maker__c flip after linking the contact). Red probe ->
 *       STOP and escalate to Architect; never silently grant rep edit rights
 *       (that would contradict the PO CRUD spec).
 *   F1  the Read-PS holder READS the three Opportunity fields (SOQL + describe)
 *       and READS the rule object (the gate's config SOQL runs in every user's
 *       context — PO: automation reads the configuration without Edit rights);
 *       cannot write the flags (editable=false in the released PS) and cannot
 *       CUD the rule. The P1 insert itself proves the rep path needs no grant
 *       (before-context assignment is not DML — house 436/505).
 *   F2  the mandatory negative for the fields: a colleague with NO grant does
 *       not even see the three fields (describe inaccessible + rejected SOQL)
 *       and cannot touch the rule object at all.
 *   F3  the Sales-Ops PS holder (Rule + Read + Write, the S1 assignment) has
 *       FULL CUD on the rule object (AC5 positive path); the config-trigger
 *       recompute in that context needs the Write grant (house 459).
 *   F4  the Write-PS holder CAN edit the flags (the P3/P4 recompute contexts
 *       work) — and only for those holders.
 *
 * Mixed DML house rule (442/467): User + PermissionSetAssignment setup DML
 * strictly first, every business DML/SOQL afterwards inside System.runAs.
 * The negatives are getDescribe().isAccessible() plus a rejected SOQL/insert —
 * never a "refused Apex update" of a field the user could write anyway.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
@isTest
public class SCRUM506_DecisionMakerFlsTest {

    private static final String READ_PS = 'SCRUM506_DecisionMaker_Read';
    private static final String RULE_PS = 'SCRUM506_DecisionMaker_Rule';
    private static final String WRITE_PS = 'SCRUM506_DecisionMaker_Write';

    private static User mkUser(String tag, List<String> psNames) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Scr506Fls-' + tag,
            Alias = ('f506' + tag).left(8),
            Email = 'scr506fls-' + tag + '@example.invalid',
            Username = 'scr506fls-' + tag + '-' + DateTime.now().getTime() + '@example.invalid',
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

    // The FOREIGN PSs every fixture user that inserts an Opportunity needs:
    // the 381/449/459 Opportunity triggers write and SOQL their own fields
    // UNGUARDED (house 505 mkOpsUser; measured run 707WU00001YZEu0 "No such
    // column 'Followup_Required__c'"). None grants edit on a 506 field — the
    // 506 boundary assertions stay valid.
    private static List<String> foreignPs() {
        return new List<String>{
            'SCRUM381_LeadFollowUp',
            'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write',
            'SCRUM449OpportunityRisk' };
    }

    // F0 — THE MANDATORY PROBE (design ADR-6/P2), first method of the class.
    @isTest
    static void probe_repWithoutWritePs_recordsDmOcr_noFlsException_jobEnqueued() {
        DecisionMakerService.clearCache();
        // The rep holds ONLY the Read PS among the 506 grants — SCRUM506_
        // DecisionMaker_WRITE is deliberately absent (PO CRUD spec: the rep
        // records the decision maker through the normal contact/role flow and
        // stays read-only on the indicator fields). The FOREIGN PSs are house
        // necessity, not 506 grants: the Opportunity triggers of 381/449/459
        // write and SOQL their own fields UNGUARDED (measured: 505's fixture
        // users needed them; run 707WU00001YZEu0 "No such column
        // 'Followup_Required__c'"). None of them grants edit on a 506 field,
        // so the probe stays valid.
        List<String> repPs = new List<String>{ READ_PS };
        repPs.addAll(foreignPs());
        User rep = mkUser('f0probe', repPs);
        System.runAs(rep) {
            // The rep creates the whole fixture — sharing cannot skew the probe.
            Opportunity o = new Opportunity(
                Name = 'TEST-506-F0',
                StageName = 'Prospecting',
                Amount = 2000.00,
                CloseDate = Date.today().addDays(25)
            );
            insert o; // P1 in-memory flag write under a Read-only user — no exception expected (house 436/505)
            Contact c = new Contact(LastName = 'Probe Decisionmaker');
            insert c;

            Boolean threw = false;
            String msg = '';
            try {
                insert new OpportunityContactRole(
                    OpportunityId = o.Id, ContactId = c.Id, Role = 'Decision Maker');
            } catch (Exception e) {
                threw = true;
                msg = e.getMessage();
            }
            System.assertEquals(false, threw,
                'F0/PROBE: the rep without the Write PS recorded a DM OCR — got: ' + msg);
            System.assertEquals(1, DecisionMakerService.enqueueCalls,
                'F0/PROBE: the OCR trigger enqueued exactly one recompute job');
        }
        // The queueable itself does NOT run in test context (platform behaviour).
        // The live proof of the system-context write is Org-Setup S1/S3: after
        // the DM link, a rep WITHOUT Write-PS reads Has_Decision_Maker__c = true.
        // If that read-back is red in the org: STOP, escalate to Architect —
        // never grant rep edit rights silently.
    }

    // F1 — the Read-PS holder reads the fields and the rule; nobody writes them by hand.
    @isTest
    static void readPsHolder_readsFieldsAndRule_cannotWriteAnything() {
        DecisionMakerService.clearCache();
        List<String> holderPs = new List<String>{ READ_PS };
        holderPs.addAll(foreignPs());
        User holder = mkUser('f1holder', holderPs);
        User ops = mkUser('f1ops', new List<String>{ RULE_PS, READ_PS, WRITE_PS });
        // The rule fixture is created by an OPS fixture user, NOT by the test's
        // running user: the config-trigger recompute SOQLs the three NEW fields,
        // and the running user of a VALIDATE run lacks FLS on them (measured:
        // "No such column 'Has_Decision_Maker__c'" outside runAs with a PS).
        // Business DML starts only after ALL setup DML (house mixed-DML rule).
        System.runAs(ops) {
            insert new Decision_Maker_Rule__c(
                Amount_Threshold__c = 1000.00, Start_Stage__c = 'Negotiation/Review');
        }

        System.runAs(holder) {
            Opportunity fresh = new Opportunity(
                Name = 'TEST-506-F1',
                StageName = 'Prospecting',
                Amount = 1200.00,
                CloseDate = Date.today().addDays(25)
            );
            insert fresh; // 1200 >= 1000, no DM -> P1 marks it missing WITHOUT any Write grant

            List<Opportunity> found = [
                SELECT Id, Has_Decision_Maker__c, Decision_Maker_Names__c,
                       Is_Decision_Maker_Missing__c
                FROM Opportunity WHERE Id = :fresh.Id
            ];
            System.assertEquals(1, found.size(), 'F1: the holder reads exactly its own fixture row');
            System.assertEquals(true, found[0].Is_Decision_Maker_Missing__c,
                'F1: the P1 insert path marked the deal missing for a Read-only user');

            System.assertEquals(true, Opportunity.Has_Decision_Maker__c.getDescribe().isAccessible(),
                'F1: the Read-PS makes Has_Decision_Maker__c readable');
            System.assertEquals(true, Opportunity.Decision_Maker_Names__c.getDescribe().isAccessible(),
                'F1: the Read-PS makes Decision_Maker_Names__c readable');
            System.assertEquals(true, Opportunity.Is_Decision_Maker_Missing__c.getDescribe().isAccessible(),
                'F1: the Read-PS makes Is_Decision_Maker_Missing__c readable');
            System.assertEquals(false, Opportunity.Has_Decision_Maker__c.getDescribe().isUpdateable(),
                'F1: the flags are not editable by hand for a Read-only holder '
                + '(house 459: the recompute DML runs under the Write PS, never for UI edits)');
            System.assertEquals(false, Opportunity.Is_Decision_Maker_Missing__c.getDescribe().isUpdateable(),
                'F1: Is_Decision_Maker_Missing__c is not editable by hand');

            // The gate's config SOQL runs in EVERY user's context (PO CRUD spec)
            // — the Read-PS carries object-level read on the rule object.
            List<Decision_Maker_Rule__c> rules = [
                SELECT Id, Amount_Threshold__c, Start_Stage__c FROM Decision_Maker_Rule__c
            ];
            System.assertEquals(1, rules.size(), 'F1: the holder reads the rule object');

            boolean insertRejected = false;
            try {
                insert new Decision_Maker_Rule__c(
                    Amount_Threshold__c = 2000.00, Start_Stage__c = 'Proposal/Price Quote');
            } catch (Exception e) {
                insertRejected = true;
            }
            System.assertEquals(true, insertRejected,
                'F1: the Read-PS holder cannot CREATE the rule');

            boolean updateRejected = false;
            try {
                rules[0].Amount_Threshold__c = 2000.00;
                update rules[0];
            } catch (Exception e) {
                updateRejected = true;
            }
            System.assertEquals(true, updateRejected,
                'F1: the Read-PS holder cannot EDIT the rule');

            boolean deleteRejected = false;
            try {
                delete rules[0];
            } catch (Exception e) {
                deleteRejected = true;
            }
            System.assertEquals(true, deleteRejected,
                'F1: the Read-PS holder cannot DELETE the rule');
        }
    }

    // F2 — the mandatory negative: without ANY grant the fields and the rule
    // object are invisible. Before Done: this row is the house negative-access test.
    @isTest
    static void withoutAnyGrant_theFieldsAndRuleAreInvisible() {
        DecisionMakerService.clearCache();
        User blind = mkUser('f2blind', new List<String>());
        System.runAs(blind) {
            boolean objectVisible = Opportunity.SObjectType.getDescribe().isAccessible();
            System.assert(objectVisible,
                'F2 precondition: the colleague must be able to open the Opportunity — '
                + 'otherwise the asserts below would pass for the wrong reason');

            System.assertEquals(false, Opportunity.Has_Decision_Maker__c.getDescribe().isAccessible(),
                'F2: without the Read-PS, Has_Decision_Maker__c is not even visible');
            System.assertEquals(false, Opportunity.Decision_Maker_Names__c.getDescribe().isAccessible(),
                'F2: without the Read-PS, Decision_Maker_Names__c is not visible');
            System.assertEquals(false, Opportunity.Is_Decision_Maker_Missing__c.getDescribe().isAccessible(),
                'F2: without the Read-PS, Is_Decision_Maker_Missing__c is not visible');

            boolean queryRejected = false;
            try {
                // Eine nackte SOQL-Anweisung ohne Zuweisung ist kein gültiger
                // Statement — in eine Liste binden (house finding 505 F2).
                List<Opportunity> blindRead = [
                    SELECT Id, Has_Decision_Maker__c FROM Opportunity LIMIT 1
                ];
                System.assert(blindRead.size() >= 0,
                    'F2: unreachable — the query must throw for a blind user');
            } catch (Exception e) {
                queryRejected = true;
            }
            System.assertEquals(true, queryRejected,
                'F2: SOQL served the decision-maker fields to a colleague without the PS');

            System.assertEquals(false, Decision_Maker_Rule__c.SObjectType.getDescribe().isAccessible(),
                'F2: without the Rule-PS the rule object is not visible at all');
            boolean ruleInsertRejected = false;
            try {
                insert new Decision_Maker_Rule__c(
                    Amount_Threshold__c = 1000.00, Start_Stage__c = 'Negotiation/Review');
            } catch (Exception e) {
                ruleInsertRejected = true;
            }
            System.assertEquals(true, ruleInsertRejected,
                'F2: the rule-object CREATE was served to a user without the PS');
        }
    }

    // F3 — the Sales-Ops holder (S1 assignment: Rule + Read + Write) has full
    // CUD on the rule object; the config-trigger recompute in this context
    // needs the Write grant (house 459, measured in 505 F3).
    @isTest
    static void salesOpsPsHolder_hasFullCudOnTheRuleObject() {
        DecisionMakerService.clearCache();
        User ops = mkUser('f3ops', new List<String>{ RULE_PS, READ_PS, WRITE_PS });
        System.runAs(ops) {
            System.assertEquals(true, Decision_Maker_Rule__c.SObjectType.getDescribe().isAccessible(),
                'F3 precondition: the Rule-PS makes the rule object accessible');

            // Variable named ruleRec: no reserved words here, but house naming.
            Decision_Maker_Rule__c ruleRec = new Decision_Maker_Rule__c(
                Amount_Threshold__c = 1000.00,
                Start_Stage__c = 'Negotiation/Review'
            );
            insert ruleRec; // CREATE — fires the config trigger -> recomputeAllOpen (needs Write)
            System.assertEquals(true, Decision_Maker_Rule__c.SObjectType.getDescribe().isCreateable(),
                'F3: create is granted');

            ruleRec.Amount_Threshold__c = 5000.00;
            update ruleRec; // UPDATE — same recompute path

            List<Decision_Maker_Rule__c> found = [
                SELECT Id, Amount_Threshold__c, Start_Stage__c
                FROM Decision_Maker_Rule__c WHERE Id = :ruleRec.Id
            ];
            System.assertEquals(1, found.size(), 'F3: READ works for the holder');
            System.assertEquals(5000.00, found[0].Amount_Threshold__c,
                'F3: the holder edited the threshold');

            delete ruleRec; // DELETE — rule off -> recompute clears all Missing flags
            List<Decision_Maker_Rule__c> afterDelete = [
                SELECT Id FROM Decision_Maker_Rule__c WHERE Id = :ruleRec.Id
            ];
            System.assertEquals(0, afterDelete.size(), 'F3: the holder deleted the rule');
        }
    }

    // F4 — the Write-PS holder CAN edit the flags (P3/P4 contexts work).
    @isTest
    static void writePsHolder_canEditTheFlags() {
        DecisionMakerService.clearCache();
        List<String> writerPs = new List<String>{ READ_PS, WRITE_PS };
        writerPs.addAll(foreignPs());
        User writer = mkUser('f4writer', writerPs);
        System.runAs(writer) {
            Opportunity o = new Opportunity(
                Name = 'TEST-506-F4',
                StageName = 'Prospecting',
                Amount = 1200.00,
                CloseDate = Date.today().addDays(25)
            );
            insert o;
            update new Opportunity(
                Id = o.Id,
                Has_Decision_Maker__c = true,
                Decision_Maker_Names__c = 'Someone Important'
            );
            List<Opportunity> found = [
                SELECT Id, Has_Decision_Maker__c, Decision_Maker_Names__c
                FROM Opportunity WHERE Id = :o.Id
            ];
            System.assertEquals(true, found[0].Has_Decision_Maker__c,
                'F4: the Write-PS holder can set the flags (recompute contexts)');
            System.assertEquals('Someone Important', found[0].Decision_Maker_Names__c,
                'F4: ... and the names field');
        }
    }
}