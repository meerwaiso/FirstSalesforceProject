/**
 * [SCRUM-509] DiscountApprovalEscalationBatch — AC9: Mahnung nach X Werktagen ohne Entscheidung,
 * Eskalation Y Werktage nach der Mahnung auf die nächste Stufe.
 *
 * Chunk 200, eine SOQL pro Chunk (QueryLocator), Requests/Entries/Shares gesammelt,
 * eine enqueueJob pro Chunk (house 447: Payload im Job, keine SOQL im Job).
 * Werktage = Mo-Fr ohne Feiertagskalender (O-3); Frist ab Antrag-CreatedDate bzw. Reminded_On.
 * Fallback ohne höhere Stufe / ohne Level-2-Approver (O-5): Status bleibt Pending,
 * Historie Escalated, Benachrichtigung an Requester und Sales-Ops-Halter.
 */
global class DiscountApprovalEscalationBatch implements Database.Batchable<SObject>, Database.Stateful {

    @testVisible public static Integer chunkCount = 0;

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, CreatedDate, Reminded__c, Reminded_On__c, Current_Level__c, Current_Approver__c,
                   Requested_By__c, Opportunity__c, Requested_Discount_Pct__c, Reason__c,
                   Opportunity_Amount_Snapshot__c, Status__c
            FROM Discount_Request__c
            WHERE Status__c = 'Pending'
        ]);
    }

    global void execute(Database.BatchableContext bc, List<Discount_Request__c> scope) {
        chunkCount++;
        Discount_Approval_Config__c cfg = DiscountApprovalService.getConfig();
        if (cfg == null || scope.isEmpty()) { return; }

        Set<Id> oppIds = new Set<Id>();
        Set<Id> repIds = new Set<Id>();
        for (Discount_Request__c r : scope) {
            oppIds.add(r.Opportunity__c);
            if (r.Requested_By__c != null) { repIds.add(r.Requested_By__c); }
        }
        List<Id> oppIdList = new List<Id>(oppIds); // SCRUM-488
        Map<Id, Opportunity> opps = new Map<Id, Opportunity>(
            [SELECT Id, Amount, Discount_in_Pct__c, StageName FROM Opportunity WHERE Id IN :oppIdList]);
        Map<Id, Id> repToManager = DiscountApprovalService.loadMappings(repIds);
        Set<Id> baseApprovers = new Set<Id>();
        for (Id mgr : repToManager.values()) { baseApprovers.add(mgr); }
        if (cfg.Level2_Approver__c != null) { baseApprovers.add(cfg.Level2_Approver__c); }
        Map<Id, Discount_Delegation__c> delegations =
            DiscountApprovalService.loadActiveDelegations(baseApprovers);

        Integer reminderDays = (cfg.Reminder_Working_Days__c == null) ? 2 : cfg.Reminder_Working_Days__c.intValue();
        Integer graceDays = (cfg.Escalation_Grace_Working_Days__c == null) ? 2 : cfg.Escalation_Grace_Working_Days__c.intValue();

        List<Discount_Request__c> toUpdate = new List<Discount_Request__c>();
        List<Discount_Approval_Entry__c> entries = new List<Discount_Approval_Entry__c>();
        if (!notices.isEmpty()) {
            DiscountApprovalService.notifyUsers(notices,
                'Discount approval follow-up (SCRUM-509 escalation):');
        }
    }

    global void finish(Database.BatchableContext bc) { }

    private static void queueNotice(Map<Id, List<String>> notices, Discount_Request__c r, Id userId) {
        if (userId == null) { return; }
        if (!notices.containsKey(userId)) { notices.put(userId, new List<String>()); }
        notices.get(userId).add(DiscountApprovalService.noticeLine(r));
    }

    /** Halter der Sales-Ops-PS (O-5-Fallback): eine SOQL, sobald nötig. */
    private static Set<Id> salesOpsHolders() {
        Set<Id> out = new Set<Id>();
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name = 'SCRUM509_DiscountApproval_SalesOps' LIMIT 1];
        if (ps.isEmpty()) { return out; }
        for (PermissionSetAssignment psa : [SELECT AssigneeId FROM PermissionSetAssignment
                                            WHERE PermissionSetId = :ps[0].Id]) {
            out.add(psa.AssigneeId);
        }
        return out;
    }
}