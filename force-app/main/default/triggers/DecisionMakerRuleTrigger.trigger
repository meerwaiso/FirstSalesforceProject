/**
 * [SCRUM-506] Singleton guard + immediate propagation on the rule object.
 *
 * before insert — exactly one record, enforced in Apex (a single-record config
 * has no platform unique constraint): if a rule already exists, or the insert
 * itself carries more than one record, every new record is refused with
 * addError (German message, house 505 StageStallLimitTrigger pattern).
 *
 * after insert, after update, after delete — DecisionMakerService.recomputeAllOpen():
 * a threshold/stage change applies IMMEDIATELY to all open deals (AC5, Sales-Ops
 * self-service without IT), and deleting the rule switches the gate off and
 * clears every Missing flag. The recompute DML touches Opportunities, not rule
 * records -> no recursion into this trigger.
 *
 * The recompute runs in the EDITING user's context (house 459) — Sales-Ops
 * users hold SCRUM506_DecisionMaker_Write for exactly this path (S1).
 *
 * Trigger.new is NULL in the after-delete context (house finding, 505) — the
 * recompute does not need Trigger.new, so delete is covered by the same call.
 */
trigger DecisionMakerRuleTrigger on Decision_Maker_Rule__c (
    before insert, after insert, after update, after delete) {

    if (Trigger.isBefore) {
        Integer existing = [SELECT COUNT() FROM Decision_Maker_Rule__c];
        if (existing + Trigger.new.size() > 1) {
            for (Decision_Maker_Rule__c r : Trigger.new) {
                r.Amount_Threshold__c.addError(
                    'Es gibt genau eine Decision-Maker-Regel. Der bestehende Record '
                    + 'muss stattdessen bearbeitet werden.');
            }
        }
        return;
    }

    DecisionMakerService.recomputeAllOpen();
}