/**
 * [SCRUM-577] CourseViabilityScheduler - nightly Viability-Watch (AC1).
 * Startet den CourseViabilityBatch, keine eigene Logik (Haus
 * DemoReservationScheduler/553 Form).
 *
 * CRON: 0 0 5 * * ?  (taeglich 05:00). House-reserviert sind 03:00
 * (GroupRollup), 04:00 (550-Proposal), 04:30 (553), 06:00
 * (OpportunityOverdue); 05:00 ist frei (gemessen: Org-Job-Liste
 * 31.12.2026, keine 05:00-Kollision ausser SCRUM-505/561-Proposal,
 * die selbst nicht als CronTrigger registriert sind - gemessen via
 * CronTrigger-Query).
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata - der
 * CRON-Eintrag wird NICHT per Deploy angelegt und muss in der Org
 * gesetzt werden:
 *
 *   System.schedule('SCRUM-577 CourseViabilityWatch', '0 0 5 * * ?',
 *                   new CourseViabilityScheduler());
 *
 * Test-Org: Org-Step durch developer-agent. Prod-Org: bei Release
 * durch @devops-agent. OHNE diesen Schritt laeuft der Code deployed,
 * aber NIE (Haus 550).
 *
 * @author developer-agent
 * @date 2026-12-31
 */
global class CourseViabilityScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new CourseViabilityBatch(),
                                           CourseViabilityBatch.DEFAULT_BATCH_SIZE);
        System.debug('SCRUM-577 CourseViabilityScheduler: Viability-Batch gestartet, Id=' + batchId);
    }
}
