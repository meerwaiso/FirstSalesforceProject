/**
 * [SCRUM-562] Dünne Trigger-Delegation fuer Rahmenvertrag_Ausnahme__c —
 * alle Logik liegt in RahmenvertragAusnahmeHandler (Design ADR-3/ADR-9).
 *
 * before insert/update/delete: Parent-Lock, Recalc-Enqueue (Deckung
 * ändert sich). Keine Historie (Ausnahmen sind keine getrackten
 * Bedingungen, ADR-7).
 */
trigger RahmenvertragAusnahmeTrigger on Rahmenvertrag_Ausnahme__c (before insert, before update, before delete) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            RahmenvertragAusnahmeHandler.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            RahmenvertragAusnahmeHandler.handleBeforeUpdate(Trigger.new);
        } else if (Trigger.isDelete) {
            RahmenvertragAusnahmeHandler.handleBeforeDelete(Trigger.old);
        }
    }
}
