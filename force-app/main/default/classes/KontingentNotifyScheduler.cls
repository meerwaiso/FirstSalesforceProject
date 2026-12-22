/**
 * [SCRUM-550] KontingentNotifyScheduler — startet nur den Batch, keine
 * eigene Logik (Haus GroupRollupNightlyScheduler/AccountReactivation
 * shape).
 *
 * CRON: 0 0 4 * * ?  (taeglich 04:00 — Design ADR-6).
 * Kollisionsbefund (22.12., Notizen-dev): Test-Org hat 0 geplante
 * CronTriggers; 04:00 ist im Repo nur VORSCHLAG (AccountSatisfaction,
 * nicht eingeplant); CommissionStatement laeuft 04:00 nur am 1. im
 * Monat. 03:00 (GroupRollupNightly) und 06:00 (OpportunityOverdue)
 * bleiben house-reserved und werden NICHT beruehrt.
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der
 * CRON-Eintrag wird NICHT per Deploy angelegt und muss in der Org
 * gesetzt werden:
 *
 *   System.schedule('SCRUM-550 KontingentNotify', '0 0 4 * * ?',
 *                   new KontingentNotifyScheduler());
 *
 * Test-Org: Org-Step durch developer-agent (Org-Step S6 im Design § 9).
 * Prod-Org: Org-Step bei Release durch @devops-agent. OHNE diesen
 * Schritt laeuft der Code deployed, aber NIE.
 *
 * @author developer-agent
 * @date 2026-12-22
 */
global class KontingentNotifyScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new KontingentNotifyJob(),
                                           KontingentNotifyJob.DEFAULT_BATCH_SIZE);
        System.debug('SCRUM-550 KontingentNotifyScheduler: Batch gestartet, Id='
                     + batchId);
    }
}