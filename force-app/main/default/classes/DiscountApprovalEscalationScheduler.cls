/**
 * [SCRUM-509] DiscountApprovalEscalationScheduler — nächtlicher Lauf der Eskalations-Batch (AC9).
 * House pattern OpportunityOverdueScheduler: nur Delegation an die Batch, Chunk 200.
 * Die Scheduling-Aktivierung ist ein Org-Schritt (System.schedule), CronTrigger ist in der
 * Test-Org nicht querybar (Messpunkt SCRUM-445/505) — Evidenz = System.schedule akzeptiert.
 */
global class DiscountApprovalEscalationScheduler implements Schedulable {
    global void execute(SchedulableContext ctx) {
        Database.executeBatch(new DiscountApprovalEscalationBatch(), 200);
    }
}