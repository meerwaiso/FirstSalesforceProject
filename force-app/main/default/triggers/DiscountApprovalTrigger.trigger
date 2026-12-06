/**
 * [SCRUM-509] DiscountApprovalTrigger — Opportunity-Anbindung des mehrstufigen Freigabeprozesses.
 *
 * before insert: Close-Won-Gate (Apex, weil die ValRule No_Won_Without_Approval deaktiviert ist —
 *   sie kann die Config-Objekte nicht lesen; Discount_Hard_Cap_25 bleibt aktiv).
 * before update: Invalidierung + Auto-Anlage + Close-Won-Gate (DiscountApprovalHandler).
 * after insert: Auto-Anlage des Freigabe-Antrags für neue Chancen über dem Schwellen.
 *
 * Entscheidungen (Approved/Rejected) laufen NICHT mehr über den Picklist-Edit auf der Opportunity
 * (445-Weg ersetzt), sondern über DiscountApprovalController auf dem Discount_Request__c-Record.
 */
trigger DiscountApprovalTrigger on Opportunity (before insert, before update, after insert, after update) {
    if (Trigger.isBefore && Trigger.isInsert) {
        DiscountApprovalHandler.handleBeforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        DiscountApprovalHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
    } else if (Trigger.isAfter && Trigger.isInsert) {
        DiscountApprovalHandler.handleAfterInsert(Trigger.new);
    } else if (Trigger.isAfter && Trigger.isUpdate) {
        DiscountApprovalHandler.handleAfterUpdate();
    }
}