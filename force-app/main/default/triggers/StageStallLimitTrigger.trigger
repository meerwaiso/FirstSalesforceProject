/**
 * [SCRUM-505] Guard + immediate propagation on the Sales-Ops limit object.
 *
 * before insert, before update — one-record-per-stage guard: picklists have
 * no unique constraint, so a duplicate StageName__c is rejected here with
 * addError (design §Data-model-1). On update the record's OWN row is excluded
 * from the comparison.
 *
 * after insert, after update, after delete — collect the touched stages and
 * recompute their open deals (OpportunityStallService.recomputeForStage). An
 * update where the stage VALUE changed must recompute BOTH the old and the
 * new stage. This is what makes a limit edit/delete apply immediately to all
 * open deals of the stage (AC4). The recompute DML touches Opportunities,
 * not limit records -> no recursion into this trigger.
 *
 * No after undelete: undelete of a limit record leaves the stage's deals
 * exactly as they were; the nightly job (05:00) refreshes them.
 */
trigger StageStallLimitTrigger on Stage_Stall_Limit__c (
    before insert, before update, after insert, after update, after delete) {

    // ---- one record per stage ------------------------------------------------
    if (Trigger.isBefore) {
        Set<String> staged = new Set<String>();
        for (Stage_Stall_Limit__c l : Trigger.new) {
            staged.add(l.StageName__c);
        }
        Map<String, Stage_Stall_Limit__c> existing = new Map<String, Stage_Stall_Limit__c>();
        for (Stage_Stall_Limit__c l : [
                SELECT Id, StageName__c FROM Stage_Stall_Limit__c
                WHERE StageName__c IN :staged]) {
            existing.put(l.StageName__c, l);
        }
        for (Stage_Stall_Limit__c l : Trigger.new) {
            Stage_Stall_Limit__c other = existing.get(l.StageName__c);
            if (other != null && (Trigger.isInsert || other.Id != l.Id)) {
                l.StageName__c.addError(
                    'Für diese Stage existiert bereits ein Stall-Limit ('
                    + other.Id + '). Es gilt genau ein Limit pro Stage.');
            }
        }
        return;
    }

    // ---- immediate propagation (AC4) -----------------------------------------
    Set<String> touched = new Set<String>();
    if (Trigger.isUpdate) {
        for (Stage_Stall_Limit__c old : Trigger.old) {
            touched.add(old.StageName__c);
        }
    }
    if (Trigger.isDelete) {
        for (Stage_Stall_Limit__c old : Trigger.old) {
            touched.add(old.StageName__c);
        }
    }
    // Trigger.new is NULL in the after-delete context — measured NPE at this
    // exact line in run 707WU00001YZEu0 (T4 + F3). Delete collects from
    // Trigger.old only.
    if (!Trigger.isDelete) {
        for (Stage_Stall_Limit__c l : Trigger.new) {
            touched.add(l.StageName__c);
        }
    }
    for (String stage : touched) {
        // SCRUM-517 ADR-2 step 2: a limit save must not die on the recompute
        // error path ("keine Exception killt den Save"). The recompute now runs
        // in SYSTEM_MODE (OpportunityStallService), so the FLS wall is gone;
        // the catch is the safety net — if anything else ever fails here, the
        // limit transaction survives and the nightly run (05:00) heals the
        // stage's marks.
        try {
            OpportunityStallService.recomputeForStage(stage);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN,
                'SCRUM-517: recomputeForStage(' + stage + ') failed, limit save survives: '
                + e.getMessage());
        }
    }
}
