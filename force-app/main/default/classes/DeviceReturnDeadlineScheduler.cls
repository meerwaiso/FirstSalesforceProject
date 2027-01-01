/**
 * SCRUM-587 Customer returns: schedulable for the daily overdue-reminder
 * batch (AC7). Only starts the batch, no own logic (house shape
 * RecallDeadlineScheduler, SCRUM-564/436).
 *
 * CRON: 0 0 7 * * ?  (daily, 07:00) — 07:00 is free (measured in 564:
 * 01:00-06:00 + Sonderlagen are occupied).
 *
 * IMPORTANT: scheduled jobs are RUNTIME objects, NOT metadata — the CRON
 * entry is NOT created by a deploy and must be set in the org:
 *
 *   System.schedule('SCRUM-587 DeviceReturnDeadline', '0 0 7 * * ?',
 *                   new DeviceReturnDeadlineScheduler());
 *
 * WITHOUT this org step the code is deployed but NEVER runs.
 * Test-Org: Developer with this ticket's implementation deploy.
 * Prod-Org: @devops-agent at release.
 *
 * @author developer-agent
 * @date 2027-01-01
 */
global class DeviceReturnDeadlineScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(new DeviceReturnDeadlineBatch(),
                DeviceReturnDeadlineBatch.DEFAULT_BATCH_SIZE);
        System.debug('DeviceReturnDeadlineScheduler: Batch gestartet, Id=' + batchId);
    }
}