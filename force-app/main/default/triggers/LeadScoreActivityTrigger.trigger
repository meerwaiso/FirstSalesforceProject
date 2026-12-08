/**
 * [SCRUM-516] Task-Trigger: a completed task on a lead is the Interest signal
 * (ADR-5: Task WHOId is the only lead-activity link in this org; EmailMessage
 * has no LeadId and 0 rows — measured). Bulkified: the affected lead Ids are
 * collected and ONE service call follows — no SOQL/DML per task (design
 * Governor-Limit section). Exception caught at the lowest level: completing a
 * task must never die because of scoring (AC3 hard rule).
 */
trigger LeadScoreActivityTrigger on Task (after insert, after update) {
    Set<Id> leadIds = new Set<Id>();
    for (Task t : Trigger.new) {
        if (t.Status == 'Completed'
            && t.WhoId != null
            && t.WhoId.getSObjectType() == Lead.SObjectType) {
            leadIds.add(t.WhoId);
        }
    }
    if (leadIds.isEmpty()) {
        return;
    }
    try {
        List<Lead> leads = [
            SELECT Id, IsConverted, Status, Industry, LeadSource,
                   NumberOfEmployees
            FROM Lead
            WHERE Id IN :leadIds
        ];
        LeadScoreService.computeForLeads(leads);
    } catch (Exception e) {
        System.debug(LoggingLevel.WARN,
            'SCRUM-516 scoring skipped on task: ' + e.getMessage());
    }
}