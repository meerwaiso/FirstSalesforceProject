/**
 * SCRUM-564 Product Recall: resolution entries (AC8, AC14, AC15).
 *
 * IMMUTABLE like the contact entries: every update/delete refused, for
 * everyone including the creator. Corrections are NEW rows (Supersedes +
 * mandatory reason).
 *
 * Derivation after insert:
 *  - the affected device becomes Resolved (a correction chain does not
 *    un-resolve it — all four resolution types settle the device, the
 *    written customer waiver included);
 *  - the parent recall customer is recounted (Device_Total / Device_Open);
 *    0 open of >0 total => Finished + Finished_At. No auto-close of the
 *    recall itself — the close guard in RecallHandler decides (design).
 *
 * AC15 entry permission via RecallEntryGuard (QM any, Service any,
 * Sales own/deputy).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class RecallResolutionHandler {

    public static void handleBeforeInsert(List<Recall_Resolution__c> newRecords) {
        // AC15: who may record for which customer (account from the ADP rows).
        Set<Id> adpIds = new Set<Id>();
        for (Recall_Resolution__c r : newRecords) {
            if (r.Affected_Device__c != null) {
                adpIds.add(r.Affected_Device__c);
            }
        }
        Map<Id, Affected_Device__c> adpById = new Map<Id, Affected_Device__c>();
        if (!adpIds.isEmpty()) {
            for (Affected_Device__c a : [
                SELECT Id, Recall__c, Device__c, Account__c FROM Affected_Device__c WHERE Id IN :adpIds
            ]) {
                adpById.put(a.Id, a);
            }
        }
        Set<Id> accounts = new Set<Id>();
        for (Affected_Device__c a : adpById.values()) {
            if (a.Account__c != null) { accounts.add(a.Account__c); }
        }
        Set<Id> refused = RecallEntryGuard.refusedAccounts(accounts);

        Set<Id> supersededIds = new Set<Id>();
        for (Recall_Resolution__c r : newRecords) {
            if (r.Supersedes__c != null) { supersededIds.add(r.Supersedes__c); }
        }
        Map<Id, Recall_Resolution__c> supersededById = new Map<Id, Recall_Resolution__c>();
        if (!supersededIds.isEmpty()) {
            for (Recall_Resolution__c orig : [
                SELECT Id, Affected_Device__c FROM Recall_Resolution__c WHERE Id IN :supersededIds
            ]) {
                supersededById.put(orig.Id, orig);
            }
        }

        for (Recall_Resolution__c r : newRecords) {
            if (r.Resolution_Type__c == null || r.Resolution_Type__c == '') {
                r.addError('SCRUM-564: the resolution type is required.');
            }
            if (r.Supersedes__c != null && (r.Correction_Reason__c == null || r.Correction_Reason__c.trim() == '')) {
                r.addError('SCRUM-564: a correction (Supersedes) requires a correction reason.');
            }
            if (r.Supersedes__c != null) {
                Recall_Resolution__c orig = supersededById.get(r.Supersedes__c);
                if (orig == null) {
                    r.addError('SCRUM-564: the superseded resolution entry does not exist.');
                } else if (orig.Affected_Device__c != r.Affected_Device__c) {
                    r.addError('SCRUM-564: a correction must reference an entry of the same device row.');
                }
            }
            Affected_Device__c adp = adpById.get(r.Affected_Device__c);
            if (adp != null && adp.Account__c != null && refused.contains(adp.Account__c)) {
                r.addError('SCRUM-564: you may only record resolutions for your own customers '
                    + '(or those you cover as an active deputy).');
            }
        }
    }

    public static void handleBeforeUpdate(List<Recall_Resolution__c> newRecords, Map<Id, Recall_Resolution__c> oldMap) {
        for (Recall_Resolution__c r : newRecords) {
            r.addError('SCRUM-564: resolution entries are immutable — add a correction entry '
                + '(Supersedes + reason) instead of changing this one.');
        }
    }

    public static void handleBeforeDelete(List<Recall_Resolution__c> oldRecords) {
        for (Recall_Resolution__c r : oldRecords) {
            r.addError('SCRUM-564: resolution entries are never deleted (audit trail, AC14).');
        }
    }

    public static void handleAfterInsert(List<Recall_Resolution__c> newRecords) {
        Set<Id> adpIds = new Set<Id>();
        for (Recall_Resolution__c r : newRecords) {
            if (r.Affected_Device__c != null) { adpIds.add(r.Affected_Device__c); }
        }
        if (adpIds.isEmpty()) {
            return;
        }
        List<Affected_Device__c> adps = [
            SELECT Id, Recall__c, Account__c, Status__c FROM Affected_Device__c WHERE Id IN :adpIds
        ];
        Set<Id> recallIds = new Set<Id>();
        Set<String> pairs = new Set<String>();
        for (Affected_Device__c a : adps) {
            recallIds.add(a.Recall__c);
            pairs.add(RecallScopeService.rcuKey(a.Recall__c, a.Account__c));
        }

        RecallSystemGuard.begin();
        try {
            // 1) devices become Resolved
            List<Affected_Device__c> toResolve = new List<Affected_Device__c>();
            for (Affected_Device__c a : adps) {
                if (a.Status__c != 'Resolved') {
                    a.Status__c = 'Resolved';
                    toResolve.add(a);
                }
            }
            if (!toResolve.isEmpty()) {
                update toResolve;
            }
            // 2) recount the parent recall customers from the DB state.
            // House finding 2026-09-19: SUM(CASE WHEN ...) wird vom
            // Org-Compiler abgelehnt — zaehlen in Apex aus der geholten Liste.
            Map<String, Integer> totalByPair = new Map<String, Integer>();
            Map<String, Integer> openByPair = new Map<String, Integer>();
            for (Affected_Device__c a : [
                SELECT Recall__c, Account__c, Status__c
                FROM Affected_Device__c
                WHERE Recall__c IN :recallIds
            ]) {
                String k = RecallScopeService.rcuKey(a.Recall__c, a.Account__c);
                totalByPair.put(k, (totalByPair.containsKey(k) ? totalByPair.get(k) : 0) + 1);
                if (a.Status__c == 'Open') {
                    openByPair.put(k, (openByPair.containsKey(k) ? openByPair.get(k) : 0) + 1);
                }
            }
            List<Recall_Customer__c> rcuUpdate = new List<Recall_Customer__c>();
            for (Recall_Customer__c r : [
                SELECT Id, Recall__c, Account__c, Status__c, Device_Total__c, Device_Open__c, Finished_At__c
                FROM Recall_Customer__c
                WHERE Recall__c IN :recallIds
            ]) {
                String key = RecallScopeService.rcuKey(r.Recall__c, r.Account__c);
                if (!pairs.contains(key)) {
                    continue;
                }
                Integer total = totalByPair.containsKey(key) ? totalByPair.get(key) : 0;
                Integer open = openByPair.containsKey(key) ? openByPair.get(key) : 0;
                r.Device_Total__c = total;
                r.Device_Open__c = open;
                if (open == 0 && total > 0 && r.Status__c != 'Finished') {
                    r.Status__c = 'Finished';
                    r.Finished_At__c = System.now();
                }
                rcuUpdate.add(r);
            }
            if (!rcuUpdate.isEmpty()) {
                update rcuUpdate;
            }
        } finally {
            RecallSystemGuard.clear();
        }
    }
}
