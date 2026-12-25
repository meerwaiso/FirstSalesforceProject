/**
 * SCRUM-564 Product Recall AC12: the service colleague sees the recall
 * right in the case and records the contact there.
 *
 * openRecallsForCase: the open (not Closed) recalls of the case account,
 * with the customer's notification state and deadline.
 *
 * createContact: records a Recall_Contact__c from the case. AC15 guard via
 * RecallEntryGuard — Service PS: any customer; Sales PS: own customer or
 * active deputy; QM: any. The insert runs as the logged-in user, so the
 * entry-object FLS (create) and the immutable-entry trigger apply as usual.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public with sharing class RecallCaseController {

    public class OpenRecallRow {
        @AuraEnabled public Id recallId { get; set; }
        @AuraEnabled public String recallName { get; set; }
        @AuraEnabled public String severity { get; set; }
        @AuraEnabled public String problemDescription { get; set; }
        @AuraEnabled public String customerStatus { get; set; }
        @AuraEnabled public DateTime deadlineAt { get; set; }
        @AuraEnabled public Id recallCustomerId { get; set; }
    }

    @AuraEnabled
    public static List<OpenRecallRow> openRecallsForCase(Id caseId) {
        Case c = [SELECT Id, AccountId FROM Case WHERE Id = :caseId LIMIT 1];
        List<OpenRecallRow> rows = new List<OpenRecallRow>();
        if (c.AccountId == null) {
            return rows;
        }
        for (Recall_Customer__c r : [
            SELECT Id, Status__c, Deadline_At__c,
                   Recall__r.Name, Recall__r.Severity__c,
                   Recall__r.Problem_Description__c, Recall__r.Status__c
            FROM Recall_Customer__c
            WHERE Account__c = :c.AccountId
              AND Recall__r.Status__c != 'Closed'
            WITH SECURITY_ENFORCED
            ORDER BY Recall__r.CreatedDate DESC
        ]) {
            OpenRecallRow row = new OpenRecallRow();
            row.recallId = r.Recall__c;
            row.recallName = r.Recall__r.Name;
            row.severity = r.Recall__r.Severity__c;
            row.problemDescription = r.Recall__r.Problem_Description__c;
            row.customerStatus = r.Status__c;
            row.deadlineAt = r.Deadline_At__c;
            row.recallCustomerId = r.Id;
            rows.add(row);
        }
        return rows;
    }

    @AuraEnabled
    public static String createContact(Id recallCustomerId, String channel,
                                       Boolean personConfirmed, String statement) {
        if (recallCustomerId == null) {
            throw new RecallCaseException('Kein Recall-Kunde uebergeben.');
        }
        Recall_Customer__c rcu = [
            SELECT Id, Account__c, Recall__r.Name FROM Recall_Customer__c
            WHERE Id = :recallCustomerId LIMIT 1
        ];
        // AC15: Service -> jeder Kunde; Sales -> eigener/Zustaendigkeits-Kunde; QM -> jeder.
        Set<Id> refused = RecallEntryGuard.refusedAccounts(new Set<Id>{ rcu.Account__c });
        if (refused.contains(rcu.Account__c)) {
            throw new RecallCaseException('Sie duerfen nur Kontaktdaten fuer eigene Kunden '
                + '(oder abgedeckte Kunden) erfassen.');
        }
        Recall_Contact__c contact = new Recall_Contact__c(
            Recall_Customer__c = recallCustomerId,
            Channel__c = (channel == null || channel == '') ? 'Sonstiges' : channel,
            Person_Confirmed__c = personConfirmed,
            Statement__c = statement
        );
        insert contact;
        return 'Kontakt erfasst: ' + rcu.Recall__r.Name;
    }

    public class RecallCaseException extends Exception {}
}
