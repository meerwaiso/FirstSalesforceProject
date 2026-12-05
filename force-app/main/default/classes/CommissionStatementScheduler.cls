/**
 * [SCRUM-507] CommissionStatementScheduler — monthly generation for the previous
 * month (OP4 proposal, design ADR-8).
 *
 * CRON: 0 0 4 1 * ?  (first day of the month, 04:00)
 * Slot reasoning, measured 2026-12-05: 02:00 = SCRUM-388 AccountReactivation,
 * 03:00 = SCRUM-504 AccountLastContact, 06:00 = OpportunityOverdue → 04:00 free.
 *
 * WICHTIG: Scheduled Jobs sind LAUFZEIT-Objekte, KEINE Metadata — der CRON-Eintrag
 * wird NICHT per Deploy angelegt und muss in der Org gesetzt werden:
 *
 *   System.schedule('SCRUM-507 Commission monthly', '0 0 4 1 * ?',
 *                   new CommissionStatementScheduler());
 *
 * OHNE diesen Org-Schritt ist der Code deployed, läuft aber NIE.
 * → Org-Schritt S2: Developer in der Test-Org, DevOps im Prod-Release.
 *   Read-back: AsyncApexJob after the first fire (CronTrigger is not queryable in
 *   the Test-Org — house finding SCRUM-505).
 *
 * @author developer-agent
 * @date 2026-12-05
 */
global class CommissionStatementScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        // the month that just ended: first day of the previous month
        Date today = Date.today();
        Date previousMonth = today.toStartOfMonth().addDays(-1);
        Id batchId = CommissionStatementRebuilder.runOnce(previousMonth);
        System.debug('CommissionStatementScheduler: Batch gestartet, Id=' + batchId);
    }
}