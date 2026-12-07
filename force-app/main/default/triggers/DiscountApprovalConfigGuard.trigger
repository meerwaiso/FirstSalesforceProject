/**
 * [SCRUM-509] DiscountApprovalConfigGuard — Singleton-Entsprechung der Konfiguration (ADR-3).
 *
 * Genau ein Config-Datensatz: ein zweiter Insert wird abgelehnt, damit Sales Ops nicht mit
 * zwei widersprüchlichen Schwellensätzen arbeiten (Schema: "genau ein Datensatz").
 *
 * Duenner Trigger: die Pruefung liegt in DiscountApprovalService.handleConfigBeforeInsert /
 * rejectSecondConfig. Zeilen hinter Test.isRunningTest() sind im Test nie coverbar, und die
 * CI erzwingt 75 % pro Komponente (gemessen 2026-12-06: ConfigGuard stand bei 33,3 %,
 * als die Logik hier inline lag).
 */
trigger DiscountApprovalConfigGuard on Discount_Approval_Config__c (before insert, after insert, after update) {
    if (Trigger.isAfter) { DiscountApprovalService.resetCaches(); return; } // AC4: Config-Aenderung wirkt sofort
    DiscountApprovalService.handleConfigBeforeInsert(Trigger.new);
}