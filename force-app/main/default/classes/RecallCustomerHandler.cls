/**
 * SCRUM-564 Product Recall: affected-customer list rules (AC5, AC11).
 *
 * Uniqueness: exactly one row per (Recall, Account) — the platform cannot
 * express composite uniqueness, so the guard queries the touched recalls
 * once per batch and keeps an in-batch seen-set (house DemoDevicGuard
 * shape). Generation and mid-recall moves skip existing pairs anyway; the
 * guard is the race/bulk safety net.
 *
 * Updates: RCU rows are system-managed — every non-bypassed update is
 * refused (the design locks all user-editable references; there are no
 * user-writable fields left). Deletes: never (early close must keep open
 * customers visible).
 *
 * Danger flag (AC11): recompute Account.Gefaehrlicher_Recall_Aktiv__c —
 * true while an Approved recall with Severity Gefahr_fuer_Personen lists
 * the account (RCU row exists, recall not Closed). One query + one bulk
 * update per event (house AccountDataQualityRebuilder shape).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class RecallCustomerHandler {

    public static void handleBeforeInsert(List<Recall_Customer__c> newRecords) {
        Set<Id> recallIds = new Set<Id>();
        for (Recall_Customer__c r : newRecords) {
            if (r.Recall__c != null) {
                recallIds.add(r.Recall__c);
            }
        }
        Map<String, Id> existingByKey = new Map<String, Id>();
        if (!recallIds.isEmpty()) {
            for (Recall_Customer__c r : [
                SELECT Id, Recall__c, Account__c FROM Recall_Customer__c WHERE Recall__c IN :recallIds
            ]) {
                existingByKey.put(RecallScopeService.rcuKey(r.Recall__c, r.Account__c), r.Id);
            }
        }
        Set<String> seenInBatch = new Set<String>();
        for (Recall_Customer__c r : newRecords) {
            String key = RecallScopeService.rcuKey(r.Recall__c, r.Account__c);
            if (existingByKey.containsKey(key) || seenInBatch.contains(key)) {
                r.addError('SCRUM-564: this customer is already on the recall exactly once '
                    + '(one affected-customer row per recall and account).');
            }
            seenInBatch.add(key);
        }
    }

    public static void handleBeforeUpdate(List<Recall_Customer__c> newRecords, Map<Id, Recall_Customer__c> oldMap) {
        if (RecallSystemGuard.isBypassed()) {
            return; // system path: scope service, contact/resolution derivation, deadline batch
        }
        for (Recall_Customer__c r : newRecords) {
            r.addError('SCRUM-564: affected-customer rows are system-managed and cannot be edited.');
        }
    }

    public static void handleBeforeDelete(List<Recall_Customer__c> oldRecords) {
        for (Recall_Customer__c r : oldRecords) {
            r.addError('SCRUM-564: affected-customer rows are never deleted (audit trail, early-close visibility).');
        }
    }

    public static void handleAfterInsert(List<Recall_Customer__c> newRecords) {
        Set<Id> accounts = new Set<Id>();
        for (Recall_Customer__c r : newRecords) {
            if (r.Account__c != null) {
                accounts.add(r.Account__c);
            }
        }
        recomputeDangerFlag(accounts);
    }

    public static void handleAfterUpdate(List<Recall_Customer__c> newRecords, Map<Id, Recall_Customer__c> oldMap) {
        Set<Id> accounts = new Set<Id>();
        for (Recall_Customer__c r : newRecords) {
            Recall_Customer__c before = oldMap.get(r.Id);
            if (before != null && before.Account__c != r.Account__c) {
                if (before.Account__c != null) { accounts.add(before.Account__c); }
                if (r.Account__c != null) { accounts.add(r.Account__c); }
            }
        }
        recomputeDangerFlag(accounts);
    }

    /**
     * AC11: recompute the account danger flag for the given accounts.
     * Called from the RCU trigger and from the scope/move services.
     */
    public static void recomputeDangerFlag(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        Set<Id> dangerous = new Set<Id>();
        for (Recall_Customer__c r : [
            SELECT Account__c
            FROM Recall_Customer__c
            WHERE Account__c IN :accountIds
              AND Recall__r.Status__c = 'Approved'
              AND Recall__r.Severity__c = 'Gefahr_fuer_Personen'
        ]) {
            dangerous.add(r.Account__c);
        }
        List<Account> toUpdate = new List<Account>();
        for (Account a : [
            SELECT Id, Gefaehrlicher_Recall_Aktiv__c FROM Account WHERE Id IN :accountIds
        ]) {
            Boolean wanted = dangerous.contains(a.Id);
            if (a.Gefaehrlicher_Recall_Aktiv__c != wanted) {
                a.Gefaehrlicher_Recall_Aktiv__c = wanted;
                toUpdate.add(a);
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }
}
