/**
 * [SCRUM-505] OpportunityStallScheduler — Schedulable for the nightly recompute.
 *
 * The stall flags are event-driven (stage change, limit change) but the DAY
 * COUNT grows with the calendar: a deal that was below its limit yesterday
 * crosses it tonight without any record edit. House pattern:
 * OpportunityRiskScheduler (SCRUM-449) / OpenOpportunityHistoryScheduler
 * (SCRUM-417) — the scheduler starts the service, it holds no logic.
 *
 * CRON proposal: 0 0 5 * * ?  (daily 05:00).
 * Measured in Test-Org (SCRUM-449, 2026-10-14): documented house slots are
 * 02:00 (388), 03:00/04:00 (417/449), 06:00 (319/414). SLOTS MOVE — verify
 * against the Tooling API at scheduling time (Org-Setup S4 read-back):
 *   sf api request rest /services/data/v62.0/tooling/query
 *     ?q=SELECT+CronExpression,NextFireTime+FROM+CronTrigger
 * (`sf data query -t` rejects CronTrigger: "sObject type not supported".)
 *
 * IMPORTANT — Scheduled Jobs are RUNTIME objects, not metadata: the CRON
 * entry is NOT created by a deploy. The org step (Org-Setup S4):
 *
 *   System.schedule('SCRUM-505 Stall Monitor', '0 0 5 * * ?',
 *                   new OpportunityStallScheduler());
 *
 * Without that step the code is deployed but never runs.
 *
 * @author developer-agent
 * @date 2026-12-05
 */
global class OpportunityStallScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Integer saved = OpportunityStallService.recomputeAll();
        System.debug('OpportunityStallScheduler: ' + saved + ' Opportunities re-evaluated');
    }
}
