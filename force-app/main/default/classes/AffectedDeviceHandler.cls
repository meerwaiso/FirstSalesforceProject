/**
 * SCRUM-564 Product Recall: affected-device snapshot rules (AC5, AC10).
 *
 * Uniqueness is the TRIPLE (Recall, Device, Account), not (Recall,
 * Device): the mid-recall move by design creates a second row for the
 * same device under the new customer while the old row stays (O-2). The
 * design's "(Recall, Device)" wording cannot hold together with its own
 * AC10 move rule.
 *
 * Updates: system-managed — every non-bypassed update is refused (the
 * Status field is written only from the resolution derivation).
 * Deletes: never (audit; a move keeps the old episode visible).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class AffectedDeviceHandler {

    public static void handleBeforeInsert(List<Affected_Device__c> newRecords) {
        Set<Id> recallIds = new Set<Id>();
        for (Affected_Device__c a : newRecords) {
            if (a.Recall__c != null) {
                recallIds.add(a.Recall__c);
            }
        }
        Set<String> existingKeys = new Set<String>();
        if (!recallIds.isEmpty()) {
            for (Affected_Device__c a : [
                SELECT Recall__c, Device__c, Account__c FROM Affected_Device__c WHERE Recall__c IN :recallIds
            ]) {
                existingKeys.add(key(a));
            }
        }
        Set<String> seenInBatch = new Set<String>();
        for (Affected_Device__c a : newRecords) {
            String k = key(a);
            if (existingKeys.contains(k) || seenInBatch.contains(k)) {
                a.addError('SCRUM-564: this device is already recorded for this customer on this recall '
                    + '(one snapshot row per recall, device and customer).');
            }
            seenInBatch.add(k);
        }
    }

    public static void handleBeforeUpdate(List<Affected_Device__c> newRecords, Map<Id, Affected_Device__c> oldMap) {
        if (RecallSystemGuard.isBypassed()) {
            return; // system path: resolution derivation sets Status = Resolved
        }
        for (Affected_Device__c a : newRecords) {
            a.addError('SCRUM-564: affected-device rows are system-managed and cannot be edited.');
        }
    }

    public static void handleBeforeDelete(List<Affected_Device__c> oldRecords) {
        for (Affected_Device__c a : oldRecords) {
            a.addError('SCRUM-564: affected-device rows are never deleted (audit trail).');
        }
    }

    private static String key(Affected_Device__c a) {
        return RecallScopeService.adpKey(a.Recall__c, a.Device__c) + '|' + a.Account__c;
    }
}
