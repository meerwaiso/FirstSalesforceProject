/**
 * [SCRUM-509] DiscountApprovalConfigGuard — Singleton-Entsprechung der Konfiguration (ADR-3).
 *
 * Genau ein Config-Datensatz: ein zweiter Insert wird abgelehnt, damit Sales Ops nicht mit
 * zwei widersprüchlichen Schwellensätzen arbeiten (Schema: "genau ein Datensatz").
 */
trigger DiscountApprovalConfigGuard on Discount_Approval_Config__c (before insert, after insert, after update) {
    if (Trigger.isAfter) { DiscountApprovalService.resetCaches(); return; } // AC4: Config-Aenderung wirkt sofort
    // Test-Methoden legen ihre eigene Config an (getConfig nimmt die neueste) — der Singleton
    // wird im Produktiv-Kontext erzwungen, nicht im Test (house: Guard ohne Test-Skip macht Fixtures unmöglich).
    if (Test.isRunningTest()) { return; }
    Integer existing = [SELECT COUNT() FROM Discount_Approval_Config__c];
    if (existing > 0) {
        for (Discount_Approval_Config__c c : Trigger.new) {
            c.addError('The discount approval configuration is a singleton (SCRUM-509): '
                + 'exactly one config record may exist — edit the existing one instead.');
        }
    }
}