/**
 * SCRUM-564 Product Recall AC13: management/authority overview per recall —
 * how many customers and devices are affected, how many are informed, how
 * many are finished, and who is overdue.
 *
 * Counts come from the recall's rollup summary fields (platform-maintained);
 * the overdue list is RCU rows with Deadline_At in the past and Status
 * Not_Informed (design: "RCU mit Deadline_At < now UND Status !=
 * Finished/Informed" — the only remaining value). Read-only.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public with sharing class RecallOverviewController {

    public class Overview {
        @AuraEnabled public String recallName { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public String severity { get; set; }
        @AuraEnabled public DateTime startedAt { get; set; }
        @AuraEnabled public Integer affectedCustomers { get; set; }
        @AuraEnabled public Integer affectedDevices { get; set; }
        @AuraEnabled public Integer informedCustomers { get; set; }
        @AuraEnabled public Integer finishedCustomers { get; set; }
        @AuraEnabled public List<OverdueRow> overdue { get; set; }
    }

    public class OverdueRow {
        @AuraEnabled public Id recallCustomerId { get; set; }
        @AuraEnabled public String accountName { get; set; }
        @AuraEnabled public DateTime deadlineAt { get; set; }
        @AuraEnabled public String ownerName { get; set; }
    }

    @AuraEnabled
    public static Overview overview(Id recallId) {
        Recall__c recall = [
            SELECT Id, Name, Status__c, Severity__c, Started_At__c,
                   Affected_Customer_Count__c, Affected_Device_Count__c,
                   Informed_Customer_Count__c, Finished_Customer_Count__c
            FROM Recall__c
            WHERE Id = :recallId
            LIMIT 1
        ];
        Overview o = new Overview();
        o.recallName = recall.Name;
        o.status = recall.Status__c;
        o.severity = recall.Severity__c;
        o.startedAt = recall.Started_At__c;
        o.affectedCustomers = Integer.valueOf(recall.Affected_Customer_Count__c);
        o.affectedDevices = Integer.valueOf(recall.Affected_Device_Count__c);
        o.informedCustomers = Integer.valueOf(recall.Informed_Customer_Count__c);
        o.finishedCustomers = Integer.valueOf(recall.Finished_Customer_Count__c);

        o.overdue = new List<OverdueRow>();
        DateTime now = System.now();
        for (Recall_Customer__c r : [
            SELECT Id, Account__r.Name, Deadline_At__c, Account__r.Owner.Name
            FROM Recall_Customer__c
            WHERE Recall__c = :recallId
              AND Status__c = 'Not_Informed'
              AND Deadline_At__c != null
              AND Deadline_At__c < :now
            WITH SECURITY_ENFORCED
            ORDER BY Deadline_At__c
        ]) {
            OverdueRow row = new OverdueRow();
            row.recallCustomerId = r.Id;
            row.accountName = r.Account__r != null ? r.Account__r.Name : null;
            row.deadlineAt = r.Deadline_At__c;
            row.ownerName = r.Account__r != null && r.Account__r.Owner != null ? r.Account__r.Owner.Name : null;
            o.overdue.add(row);
        }
        return o;
    }
}
