/**
 * [SCRUM-517] Nightly trigger for SCRUM453ContactLeftReconcileBatch (ADR-3
 * Schritt 4). House pattern: AccountLastContactScheduler (SCRUM-504, CRON
 * 0 0 3 * * ?) / OpportunityStallScheduler (SCRUM-505, CRON 0 0 5 * * ?).
 *
 * Proposed CRON: 0 0 4 * * ? — slot check against the org's CronTrigger at
 * schedule time (house "SLOTS MOVE" rule): known registrations are 02:00
 * AccountReactivationScheduler, 03:00 SCRUM-504, 05:00 SCRUM-505, 06:00
 * OpportunityOverdueScheduler. 04:00 was free at design time (2026-12-09).
 *
 * Registering the schedule is an ORG step, not part of the metadata deploy:
 *   System.schedule('SCRUM-517 ContactLeft reconcile nightly',
 *                   '0 0 4 * * ?', new SCRUM453ContactLeftReconcileScheduler());
 * Evidence per house rule: System.schedule accepts + AsyncApexJob after the
 * first run (CronTrigger is not queryable via `sf data query -t`).
 */
global without sharing class SCRUM453ContactLeftReconcileScheduler implements Schedulable {

    global void execute(SchedulableContext sc) {
        Database.executeBatch(new SCRUM453ContactLeftReconcileBatch());
        System.debug(LoggingLevel.INFO, 'SCRUM-517: ContactLeft reconcile batch started');
    }
}