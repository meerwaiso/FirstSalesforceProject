/**
 * [SCRUM-562] Dünne Trigger-Delegation fuer Rahmenvertrag_Stufe__c — alle
 * Logik liegt in RahmenvertragStufeHandler (Design ADR-7/9).
 *
 * before insert/update/delete: Parent-Lock, Werte- + Schwellen-Guards,
 * Historie der Stufen-Zeile, Recalc-Enqueue.
 */
trigger RahmenvertragStufeTrigger on Rahmenvertrag_Stufe__c (before insert, before update, before delete) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            RahmenvertragStufeHandler.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            RahmenvertragStufeHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            RahmenvertragStufeHandler.handleBeforeDelete(Trigger.old);
        }
    }
}
