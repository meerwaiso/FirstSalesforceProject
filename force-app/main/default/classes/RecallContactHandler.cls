/**
 * SCRUM-564 Product Recall: contact entries (AC6, AC14, AC15).
 *
 * IMMUTABLE: every update and every delete is refused — for everyone,
 * including the creator (house CommissionStatementLockTrigger shape; the
 * check is on Trigger.oldMap because an update event only ever exists on
 * stored records). A wrong entry is corrected by a NEW row whose
 * Supersedes__c references the original, with a mandatory reason.
 *
 * Insert guards: channel required; Supersedes => reason required and the
 * superseded row must exist on the SAME recall customer; AC15 entry
 * permission via RecallEntryGuard (QM any, Service any, Sales own/deputy).
 *
 * Informed derivation (AC6): an insert with Person_Confirmed__c = true sets
 * the parent RCU to Informed (Informed_At/Informed_By) — only from
 * Not_Informed; a confirmed correction never un-informs. Bulk: one query
 * for the parents, one update.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class RecallContactHandler {

    public static void handleBeforeInsert(List<Recall_Contact__c> newRecords) {
        // AC15: who may record for which customer.
        Set<Id> rcuIds = new Set<Id>();
        for (Recall_Contact__c c : newRecords) {
            if (c.Recall_Customer__c != null) {
                rcuIds.add(c.Recall_Customer__c);
            }
        }
        Map<Id, Id> accountByRcu = new Map<Id, Id>();
        if (!rcuIds.isEmpty()) {
            for (Recall_Customer__c r : [
                SELECT Id, Account__c FROM Recall_Customer__c WHERE Id IN :rcuIds
            ]) {
                accountByRcu.put(r.Id, r.Account__c);
            }
        }
        Set<Id> accounts = new Set<Id>(accountByRcu.values());
        Set<Id> refused = RecallEntryGuard.refusedAccounts(accounts);

        // Supersedes targets must exist and sit on the same recall customer.
        Set<Id> supersededIds = new Set<Id>();
        for (Recall_Contact__c c : newRecords) {
            if (c.Supersedes__c != null) {
                supersededIds.add(c.Supersedes__c);
            }
        }
        Map<Id, Recall_Contact__c> supersededById = new Map<Id, Recall_Contact__c>();
        if (!supersededIds.isEmpty()) {
            for (Recall_Contact__c orig : [
                SELECT Id, Recall_Customer__c FROM Recall_Contact__c WHERE Id IN :supersededIds
            ]) {
                supersededById.put(orig.Id, orig);
            }
        }

        for (Recall_Contact__c c : newRecords) {
            if (c.Channel__c == null || c.Channel__c == '') {
                c.addError('SCRUM-564: the contact channel is required.');
            }
            if (c.Supersedes__c != null && (c.Correction_Reason__c == null || c.Correction_Reason__c.trim() == '')) {
                c.addError('SCRUM-564: a correction (Supersedes) requires a correction reason.');
            }
            if (c.Supersedes__c != null) {
                Recall_Contact__c orig = supersededById.get(c.Supersedes__c);
                if (orig == null) {
                    c.addError('SCRUM-564: the superseded contact entry does not exist.');
                } else if (orig.Recall_Customer__c != c.Recall_Customer__c) {
                    c.addError('SCRUM-564: a correction must reference an entry of the same customer row.');
                }
            }
            Id account = accountByRcu.get(c.Recall_Customer__c);
            if (account != null && refused.contains(account)) {
                c.addError('SCRUM-564: you may only record contacts for your own customers '
                    + '(or those you cover as an active deputy).');
            }
        }
    }

    public static void handleBeforeUpdate(List<Recall_Contact__c> newRecords, Map<Id, Recall_Contact__c> oldMap) {
        for (Recall_Contact__c c : newRecords) {
            c.addError('SCRUM-564: contact entries are immutable — add a correction entry '
                + '(Supersedes + reason) instead of changing this one.');
        }
    }

    public static void handleBeforeDelete(List<Recall_Contact__c> oldRecords) {
        for (Recall_Contact__c c : oldRecords) {
            c.addError('SCRUM-564: contact entries are never deleted (audit trail, AC14).');
        }
    }

    public static void handleAfterInsert(List<Recall_Contact__c> newRecords) {
        Set<Id> rcuIds = new Set<Id>();
        for (Recall_Contact__c c : newRecords) {
            if (c.Person_Confirmed__c && c.Recall_Customer__c != null) {
                rcuIds.add(c.Recall_Customer__c);
            }
        }
        if (rcuIds.isEmpty()) {
            return;
        }
        List<Recall_Customer__c> toUpdate = new List<Recall_Customer__c>();
        for (Recall_Customer__c r : [
            SELECT Id, Status__c FROM Recall_Customer__c WHERE Id IN :rcuIds AND Status__c = 'Not_Informed'
        ]) {
            r.Status__c = 'Informed';
            r.Informed_At__c = System.now();
            r.Informed_By__c = UserInfo.getUserId();
            toUpdate.add(r);
        }
        if (!toUpdate.isEmpty()) {
            RecallSystemGuard.begin();
            try {
                update toUpdate;
            } finally {
                RecallSystemGuard.clear();
            }
        }
    }
}
