/**
 * [SCRUM-536 AC6] The hourly scan that redistributes the OPEN leads of
 * deactivated reps within their region.
 *
 * House pattern SCRUM-483: deactivation has no trigger/flow hook on User, so
 * the redistribution is a scheduled scan, not a User trigger. The job NEVER
 * writes a User field (483 ADR-4) - a deactivation must never fail because of
 * the redistribution.
 *
 * CRON slot :35 (design: known occupied slots :05/483, 01/436, 02/388,
 * 03/417, 04/442, 06/319+414). The scheduling itself is an org step
 * (System.schedule), read back via the first AsyncApexJob.
 *
 * @author developer-agent
 * @date 2026-12-16
 */
global class LeadRedistributionScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Database.executeBatch(new LeadRedistributionBatch(), 200);
    }
}