/**
 * [SCRUM-550] StundenblockTrigger — Block-Guards + Engine-Anstoss
 * (Design § 2.1, ADR-3).
 *
 * before insert:  Anfangs_Stunden__c und Ablaufdatum__c sind required;
 *                 Anfangs > 0 (sonst ist der Block sinnlos).
 * before update:  Anfangs-Stunden-Guard — nach Insert aendert NONEIN
 *                 Anfangs_Stunden__c (addError, Design § 2.1).
 * after insert:   Rest_Stunden__c = Anfangs_Stunden__c und
 *                 OwnerId = Account.OwnerId (ein Account-Query,
 *                 SYSTEM_MODE-DML; Design § 2.1: "Init = Anfangs-Stunden
 *                 bei Insert (Trigger)", "OwnerId = Account.OwnerId").
 * after update:   Block-Aenderungen (Account__c, Ablaufdatum__c,
 *                 Konzern_Erlaubnis__c) loesen recalcAccount aus
 *                 (Design ADR-3: "Block-Aenderungen (Ablaufdatum!)
 *                 loesen recalcAccount aus"). Die Engine selbst schreibt
 *                 Rest_Stunden__c/Notify_* — ein Reflex-Recalc auf
 *                 Engine-Felder wuerde rekursiv; Rekursionsschluss per
 *                 Feldrelevance statt globalem Flag (Memory 530).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
trigger StundenblockTrigger on Stundenblock__c (
    before insert, before update, after insert, after update
) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            StundenblockHandler.validateRequired(Trigger.new);
        }
        if (Trigger.isUpdate) {
            StundenblockHandler.guardAnfangsImmutable(Trigger.new, Trigger.oldMap);
        }
    }
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            StundenblockHandler.initRestAndOwner(Trigger.new);
        }
        if (Trigger.isUpdate) {
            StundenblockHandler.enqueueRecalcOnBlockChange(Trigger.new, Trigger.oldMap);
        }
    }
}