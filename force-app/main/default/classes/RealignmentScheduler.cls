/**
 * [SCRUM-547] Nightly-Scheduler der Regionsumplanung (House-Form
 * LeadRedistributionScheduler: implements Schedulable, das Scheduln selbst
 * ist ein Org-Schritt — Evidence: System.schedule akzeptiert + AsyncApexJob
 * nach erstem Feuer; CronTrigger ist im Test-Org nicht querybar).
 *
 * (a) Pläne mit Status 'Freigegeben' und Effective_Date__c <= heute
 *     erhalten den ersten Queueable-Job der Kette
 *     (RealignmentExecutorJob — Revision R1: der Executor ist gekettet,
 *     ein Job = ein Chunk; der Scheduler ruft nur den Erst-Job auf).
 * (b) RealignmentDeputyCompletionJob (geketttete Completion-Kette über
 *     ALLE Pläne — Zeilen in 'Stellvertretung', deren Abwesenheitsfenster
 *     geschlossen ist).
 *
 * Schedulable-Kontext ist KEIN verbotener Kontext für System.enqueueJob
 * (Haus-Beleg: fünf released Scheduler rufen Database.executeBatch aus
 * Schedulable-Kontext auf — Architekt 20.12.2026); hier steht bewusst
 * enqueueJob, damit die Engine-Kette (Queueable→Queueable) durchläuft.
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
            System.enqueueJob(new RealignmentExecutorJob(plan.Id));
        }
        System.enqueueJob(new RealignmentDeputyCompletionJob());
    }
}