/**
 * [SCRUM-529] Contact-Trigger: any change that can flip the "at least one
 * contact with an email address" element of an account's data quality score.
 * insert -> AccountId; update -> Email changed OR AccountId changed (old AND
 * new); delete -> AccountId from Trigger.old (house proof:
 * LastRealContactDateTrigger). Handler: AccountDataQualityHandler.
 */
trigger ContactDataQualityTrigger on Contact (after insert, after update, after delete) {
    Set<Id> affected = new Set<Id>();

    if (Trigger.isInsert) {
        for (Contact c : Trigger.new) {
            if (c.AccountId != null) {
                affected.add(c.AccountId);
            }
        }
    } else if (Trigger.isDelete) {
        for (Contact c : Trigger.old) {
            if (c.AccountId != null) {
                affected.add(c.AccountId);
            }
        }
    } else if (Trigger.isUpdate) {
        for (Integer i = 0; i < Trigger.new.size(); i++) {
            Contact n = Trigger.new[i];
            Contact o = Trigger.old[i];
            if (n.Email != o.Email || n.AccountId != o.AccountId) {
                if (n.AccountId != null) {
                    affected.add(n.AccountId);
                }
                if (o.AccountId != null) {
                    affected.add(o.AccountId);
                }
            }
        }
    }

    if (!affected.isEmpty()) {
        AccountDataQualityHandler.handleAccountIds(affected);
    }
}