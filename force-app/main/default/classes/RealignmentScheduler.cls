/**
 * [SCRUM-547] Nightly-Scheduler der Regionsumplanung (House-Form
 * LeadRedistributionScheduler: implements Schedulable, das Scheduln selbst
 * ist ein Org-Schritt — Evidence: System.schedule akzeptiert + AsyncApexJob
 * nach erstem Feuer; CronTrigger ist im Test-Org nicht querybar).
 *
 * (a) Pläne mit Status 'Freigegeben' und Effective_Date__c <= heute
 *     erhalten je einen RealignmentExecutorBatch.
 * (b) RealignmentDeputyCompletionBatch über ALLE Pläne (Zeilen in
 *     'Stellvertretung', deren Abwesenheitsfenster geschlossen ist).
 *
 * @author developer-agent
 * @date 2026-12-20
 */
global class RealignmentScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Date today = Date.today();
        for (SalesRegionRealignment__c plan : [
                SELECT Id
                FROM SalesRegionRealignment__c
                WHERE Status__c = 'Freigegeben'
                  AND Effective_Date__c <= :today]) {
            Database.executeBatch(new RealignmentExecutorBatch(plan.Id), 20);
        }
        Database.executeBatch(new RealignmentDeputyCompletionBatch(), 20);
    }
}