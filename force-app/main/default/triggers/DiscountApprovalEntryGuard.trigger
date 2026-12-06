/**
 * [SCRUM-509] DiscountApprovalEntryGuard — append-only Enforcement der Freigabe-Historie (AC11, ADR-4).
 *
 * Blockiert update und delete für JEDEN User-Kontext, auch Admins: die Historie ist die
 * nicht änderbare Finanz-Audit-Spur. Zweite Säule neben der FLS (kein PS gibt Edit/Delete).
 * Inserts bleiben frei (System-Pfade: Trigger/Service/Batch/Controller schreiben die Einträge).
 */
trigger DiscountApprovalEntryGuard on Discount_Approval_Entry__c (before update, before delete) {
    for (Discount_Approval_Entry__c e : Trigger.new) {
        e.addError('Discount approval history is append-only (SCRUM-509 AC11): '
            + 'entries can neither be changed nor deleted.');
    }
}