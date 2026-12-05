/**
 * [SCRUM-506] OCR recompute wiring — the WHOLE trigger body is collection.
 *
 * after insert, after update, after delete, after undelete: collect the parent
 * OpportunityIds where the DM role is involved (new OR old Role in
 * DecisionMakerService.DM_ROLES — on update a role change INTO or OUT OF
 * "Decision Maker" both recompute), then enqueue ONE
 * DecisionMakerRecomputeQueueable job for the id set. No DML, no SOQL beyond
 * what the job does.
 *
 * Trigger.new is NULL in the after-delete context (house finding, measured NPE
 * in 505's StageStallLimitTrigger run 707WU00001YZEu0) — deleted records are
 * collected from Trigger.old only.
 *
 * The async job runs in SYSTEM context (ADR-6/P2): the rep stays read-only on
 * the indicator fields per the PO CRUD spec. Wiring is test-provable via the
 * service's @TestVisible enqueue counter (queueables enqueued in a test do not
 * execute — house test shape: call the service directly for logic, assert the
 * counter for wiring).
 *
 * A non-DM OCR touch (e.g. Role "Business User") collects nothing and enqueues
 * no job — enqueueRecompute() returns early on an empty set.
 */
trigger OpportunityContactRoleDecisionMakerTrigger on OpportunityContactRole (
    after insert, after update, after delete, after undelete) {

    Set<Id> oppIds = new Set<Id>();

    if (!Trigger.isDelete) {
        for (OpportunityContactRole ocr : Trigger.new) {
            if (DecisionMakerService.isDmRole(ocr.Role)) {
                oppIds.add(ocr.OpportunityId);
            }
        }
    }
    if (Trigger.isUpdate || Trigger.isDelete) {
        for (OpportunityContactRole ocr : Trigger.old) {
            if (DecisionMakerService.isDmRole(ocr.Role)) {
                oppIds.add(ocr.OpportunityId);
            }
        }
    }

    DecisionMakerService.enqueueRecompute(oppIds);
}