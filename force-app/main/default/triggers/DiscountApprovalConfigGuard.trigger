/**
 * [SCRUM-509] DiscountApprovalConfigGuard — Singleton-Entsprechung der Konfiguration (ADR-3).
 *
 * Genau ein Config-Datensatz: ein zweiter Insert wird abgelehnt, damit Sales Ops nicht mit
 * zwei widersprüchlichen Schwellensätzen arbeiten (Schema: "genau ein Datensatz").
 */
trigger DiscountApprovalConfigGuard on Discount_Approval_Config__c (before insert) {
    Integer existing = [SELECT COUNT() FROM Discount_Approval_Config__c];
    if (existing > 0) {
        for (Discount_Approval_Config__c c : Trigger.new) {
            c.addError('The discount approval configuration is a singleton (SCRUM-509): '
                + 'exactly one config record may exist — edit the existing one instead.');
        }
    }
}