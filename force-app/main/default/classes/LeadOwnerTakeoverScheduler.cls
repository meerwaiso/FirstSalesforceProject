/**
 * [SCRUM-487] Schedulable entry point of the nightly two-day takeover sweep
 * (AC11/AC12). House shape: CaseReminderScheduler (SCRUM-436).
 *
 * CRON-PROPOSAL: 0 0 1 * * ?  (daily, 01:00). Slots already taken in this org:
 * 02:00 SCRUM-388, 03:00 SCRUM-417, 04:00 SCRUM-442, 06:00 SCRUM-319/414,
 * hourly :05 SCRUM-483. 01:00 was measured free by the Architect (Befund 3);
 * read the live schedule list back before taking it.
 *
 * WICHTIG (house pitfall SCRUM-436 / SCRUM-442 / SCRUM-483): a Scheduled Job
 * is a RUNTIME object, not metadata — the deploy ships this class, it does NOT
 * create the job. Without this org step the code is deployed but never runs,
 * which is exactly the SCRUM-449 trap that made "deployed" look like evidence:
 *
 *   System.schedule('SCRUM-487 Lead Owner Takeover', '0 0 1 * * ?',
 *                   new LeadOwnerTakeoverScheduler());
 *
 * The scheduled user needs SCRUM487_Trace_System (class access + editable
 * provenance FLS): a missing grant shows up as `No such column`, which reads
 * like a missing field and is not one.
 *
 * @author developer-agent
 * @date 2026-11-29
 */
global class LeadOwnerTakeoverScheduler implements Schedulable {

    global void execute(SchedulableContext ctx) {
        Id batchId = Database.executeBatch(
            new LeadOwnerTakeoverBatch(),
            LeadOwnerTakeoverBatch.DEFAULT_BATCH_SIZE
        );
        System.debug('SCRUM-487 TakeoverScheduler: Batch gestartet, Id='
            + batchId);
    }
}
