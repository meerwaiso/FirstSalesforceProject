/**
 * [SCRUM-562] Dünne Trigger-Delegation fuer Rahmenvertrag__c — alle Logik
 * liegt in RahmenvertragHandler (House-Shape GoodwillGesteTrigger/561,
 * Design ADR-7/8/9).
 *
 * before insert: Guards, Renewal-Gate, Zyklus-Check, Historie, Recalc-Enqueue.
 * before update: Lock, Guards, Renewal-Gate (Ende-Erhoehung), Marker-Reset,
 *                Historie-Diff, Recalc-Enqueue.
 * before delete: Audit-Lock (abgelaufene Verträge nicht löschbar).
 */
trigger RahmenvertragTrigger on Rahmenvertrag__c (before insert, after insert, before update, before delete) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            RahmenvertragHandler.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            RahmenvertragHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            RahmenvertragHandler.handleBeforeDelete(Trigger.old);
        }
    } else if (Trigger.isAfter && Trigger.isInsert) {
        // Die Anlage-Historie der eigenen Bedingungen braucht die Vertrag-Id
        // — die existiert erst NACH dem Insert (before: v.Id == null).
        RahmenvertragHandler.handleAfterInsert(Trigger.new);
    }
}
