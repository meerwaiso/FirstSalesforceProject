/**
 * SCRUM-564 Product Recall: delivered-device guards and the customer-change
 * mechanism (AC1 registry, AC2 history, AC10 mid-recall move).
 *
 * Serial uniqueness: platform unique=true PLUS this guard, which names the
 * device that holds the serial (house DemoDevicGuard shape — the platform
 * gate says nothing about WHICH device owns it). One SOQL per batch.
 *
 * Product__c is required per design but CANNOT be required in metadata:
 * Product2 forbids restrict/cascade delete options and required lookups
 * need one of them (deploy-verified 2026-12-25) — so the handler guard
 * enforces it with addError.
 *
 * Customer change (after update):
 *  - one Device_Customer_History__c row (former, new, today) — AC2;
 *  - mid-recall move: an open Affected_Device__c row of an Approved recall
 *    gets a NEW row for the new customer (the new customer must be
 *    informed), the old row stays (O-2 default: the old customer's open
 *    claim remains), and the new customer's RCU is created or reopened.
 *
 * ADP uniqueness is the triple (Recall, Device, Account), NOT (Recall,
 * Device): the mid-recall move by design creates a second row for the same
 * device under the new customer while the old row stays. The design's
 * "(Recall, Device)" wording cannot hold together with its own AC10 move
 * rule; the triple is the reading that satisfies both.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public class DeliveredDeviceHandler {

    public static void handleBeforeInsert(List<Delivered_Device__c> newRecords) {
        refuseBadSerials(newRecords, null);
        refuseMissingProduct(newRecords);
    }

    public static void handleBeforeUpdate(List<Delivered_Device__c> newRecords, Map<Id, Delivered_Device__c> oldMap) {
        // Only a changed serial can create a duplicate; untouched records stay out of the query.
        List<Delivered_Device__c> changed = new List<Delivered_Device__c>();
        Set<Id> ownIds = new Set<Id>();
        for (Delivered_Device__c record : newRecords) {
            Delivered_Device__c before = oldMap.get(record.Id);
            String oldSerial = (before == null) ? null : before.Serial_Number__c;
            if (record.Serial_Number__c != oldSerial) {
                changed.add(record);
                ownIds.add(record.Id);
            }
        }
        refuseBadSerials(changed, ownIds);
        refuseMissingProduct(newRecords);
    }

    private static void refuseMissingProduct(List<Delivered_Device__c> records) {
        for (Delivered_Device__c record : records) {
            if (record.Product__c == null) {
                record.addError('Product is required on a delivered device (SCRUM-564: the recall scope filters on it).');
            }
        }
    }

    private static void refuseBadSerials(List<Delivered_Device__c> records, Set<Id> ownIds) {
        Set<String> serials = new Set<String>();
        for (Delivered_Device__c record : records) {
            String serial = record.Serial_Number__c;
            if (serial != null && serial != '') {
                serials.add(serial);
            }
        }
        if (serials.isEmpty()) {
            return;
        }
        Set<String> taken = new Set<String>();
        Map<String, String> owner = new Map<String, String>();
        for (Delivered_Device__c existing : [
            SELECT Id, Name, Serial_Number__c FROM Delivered_Device__c WHERE Serial_Number__c IN :serials
        ]) {
            if (ownIds != null && ownIds.contains(existing.Id)) {
                continue; // own records of this run are no DB reference
            }
            taken.add(existing.Serial_Number__c);
            owner.put(existing.Serial_Number__c, existing.Name);
        }
        Set<String> seenInBatch = new Set<String>();
        for (Delivered_Device__c record : records) {
            String serial = record.Serial_Number__c;
            if (serial == null || serial == '') {
                record.addError('Serial number is required on a delivered device (SCRUM-564: one serial exists exactly once).');
                continue;
            }
            if (taken.contains(serial) || seenInBatch.contains(serial)) {
                String ownerName = owner.containsKey(serial) ? owner.get(serial) : 'another device in this save';
                record.addError('Delivered devices: serial "' + serial + '" is already on device ' + ownerName
                    + ' - one serial number may belong to exactly one device.');
            }
            seenInBatch.add(serial);
        }
    }

    /**
     * After update: history row per customer change + mid-recall move rows.
     */
    public static void handleAfterUpdate(List<Delivered_Device__c> newRecords, Map<Id, Delivered_Device__c> oldMap) {
        List<Delivered_Device__c> moved = new List<Delivered_Device__c>();
        List<Device_Customer_History__c> history = new List<Device_Customer_History__c>();
        for (Delivered_Device__c record : newRecords) {
            Delivered_Device__c before = oldMap.get(record.Id);
            if (before == null) {
                continue;
            }
            Id oldCustomer = before.Customer__c;
            Id newCustomer = record.Customer__c;
            if (oldCustomer != null && newCustomer != null && oldCustomer != newCustomer) {
                moved.add(record);
                history.add(new Device_Customer_History__c(
                    Device__c = record.Id,
                    Former_Customer__c = oldCustomer,
                    New_Customer__c = newCustomer,
                    Change_Date__c = Date.today()
                ));
            }
        }
        if (!history.isEmpty()) {
            RecallSystemGuard.begin();
            try {
                insert history;
            } finally {
                RecallSystemGuard.clear();
            }
        }
        if (moved.isEmpty()) {
            return;
        }
        midRecallMove(moved);
    }

    /**
     * AC10: a device with OPEN affected-device rows of an Approved recall
     * moves to a new customer — the new customer gets a new ADP row (and an
     * RCU: created, or reopened when Finished), the old rows stay.
     */
    private static void midRecallMove(List<Delivered_Device__c> movedDevices) {
        Set<Id> deviceIds = new Set<Id>();
        Map<Id, Id> newCustomerByDevice = new Map<Id, Id>();
        for (Delivered_Device__c d : movedDevices) {
            deviceIds.add(d.Id);
            newCustomerByDevice.put(d.Id, d.Customer__c);
        }
        List<Affected_Device__c> openRows = [
            SELECT Id, Recall__c, Device__c, Account__c, Status__c
            FROM Affected_Device__c
            WHERE Device__c IN :deviceIds
              AND Status__c = 'Open'
              AND Recall__r.Status__c = 'Approved'
        ];
        if (openRows.isEmpty()) {
            return;
        }
        Set<Id> recallIds = new Set<Id>();
        Set<Id> newAccountIds = new Set<Id>();
        for (Affected_Device__c row : openRows) {
            recallIds.add(row.Recall__c);
        }
        List<Recall__c> recalls = [
            SELECT Id, Severity__c FROM Recall__c WHERE Id IN :recallIds
        ];
        Map<Id, Recall__c> recallById = new Map<Id, Recall__c>();
        for (Recall__c r : recalls) {
            recallById.put(r.Id, r);
        }

        // Existing RCU / ADP state for the touched recalls (one query each).
        Map<String, Recall_Customer__c> rcuByKey = new Map<String, Recall_Customer__c>();
        for (Recall_Customer__c r : [
            SELECT Id, Recall__c, Account__c, Status__c, Device_Total__c, Device_Open__c,
                   Deadline_At__c, Reminder_Sent_At__c, Escalation_Sent_At__c, Informed_At__c, Informed_By__c, Finished_At__c
            FROM Recall_Customer__c
            WHERE Recall__c IN :recallIds
        ]) {
            rcuByKey.put(RecallScopeService.rcuKey(r.Recall__c, r.Account__c), r);
        }
        Set<String> adpExisting = new Set<String>();
        for (Affected_Device__c a : [
            SELECT Recall__c, Device__c, Account__c FROM Affected_Device__c WHERE Recall__c IN :recallIds
        ]) {
            adpExisting.add(RecallScopeService.adpKey(a.Recall__c, a.Device__c) + '|' + a.Account__c);
        }

        List<Recall_Customer__c> rcuInsert = new List<Recall_Customer__c>();
        List<Recall_Customer__c> rcuUpdate = new List<Recall_Customer__c>();
        List<Affected_Device__c> adpInsert = new List<Affected_Device__c>();
        Set<Id> touchedAccounts = new Set<Id>();

        for (Affected_Device__c row : openRows) {
            Id newCustomer = newCustomerByDevice.get(row.Device__c);
            if (newCustomer == null || newCustomer == row.Account__c) {
                continue;
            }
            Recall__c recall = recallById.get(row.Recall__c);
            if (recall == null) {
                continue;
            }
            // New ADP episode for the new customer; old row stays (O-2).
            String akey = RecallScopeService.adpKey(row.Recall__c, row.Device__c) + '|' + newCustomer;
            if (!adpExisting.contains(akey)) {
                adpInsert.add(new Affected_Device__c(
                    Recall__c = row.Recall__c,
                    Device__c = row.Device__c,
                    Account__c = newCustomer,
                    Status__c = 'Open'
                ));
                adpExisting.add(akey);
            }
            // RCU for the new customer: create, reopen when Finished, recount otherwise.
            String rkey = RecallScopeService.rcuKey(row.Recall__c, newCustomer);
            Recall_Customer__c rcu = rcuByKey.get(rkey);
            Integer window = RecallDeadlineService.windowDaysFor(recall.Severity__c);
            DateTime newDeadline = RecallDeadlineService.deadlineFrom(System.now(), window);
            if (rcu == null) {
                rcu = new Recall_Customer__c(
                    Recall__c = row.Recall__c,
                    Account__c = newCustomer,
                    Status__c = 'Not_Informed',
                    Deadline_At__c = newDeadline,
                    Device_Total__c = 0,
                    Device_Open__c = 0
                );
                rcuInsert.add(rcu);
                rcuByKey.put(rkey, rcu);
            } else if (rcu.Status__c == 'Finished') {
                rcu.Status__c = 'Not_Informed';
                rcu.Deadline_At__c = newDeadline;
                rcu.Reminder_Sent_At__c = null;
                rcu.Escalation_Sent_At__c = null;
                rcu.Informed_At__c = null;
                rcu.Informed_By__c = null;
                rcu.Finished_At__c = null;
                rcuUpdate.add(rcu);
            }
            touchedAccounts.add(newCustomer);
        }

        if (rcuInsert.isEmpty() && rcuUpdate.isEmpty() && adpInsert.isEmpty()) {
            return;
        }
        RecallSystemGuard.begin();
        try {
            // ADP rows first: recountCounters reads the DB state, which must
            // already contain the pending move rows.
            if (!adpInsert.isEmpty()) { insert adpInsert; }
            recountCounters(rcuInsert, rcuUpdate, recallIds);
            if (!rcuInsert.isEmpty()) { insert rcuInsert; }
            if (!rcuUpdate.isEmpty()) { update rcuUpdate; }
        } finally {
            RecallSystemGuard.clear();
        }
        if (!touchedAccounts.isEmpty()) {
            RecallCustomerHandler.recomputeDangerFlag(touchedAccounts);
        }
    }

    /**
     * Recount Device_Total/Device_Open for the given (possibly new) RCU rows
     * from the ADP state in the DB plus the pending inserts.
     */
    private static void recountCounters(List<Recall_Customer__c> rcuInsert,
                                        List<Recall_Customer__c> rcuUpdate,
                                        Set<Id> recallIds) {
        Set<Id> accountIds = new Set<Id>();
        for (Recall_Customer__c r : rcuInsert) { accountIds.add(r.Account__c); }
        for (Recall_Customer__c r : rcuUpdate) { accountIds.add(r.Account__c); }
        if (accountIds.isEmpty()) {
            return;
        }
        // House finding 2026-09-19 (CaseEscalationKunde): SUM(CASE WHEN ...) wird
        // vom Org-Compiler abgelehnt — zaehlen in Apex aus der geholten Liste.
        Map<Id, Integer> totalByAccount = new Map<Id, Integer>();
        Map<Id, Integer> openByAccount = new Map<Id, Integer>();
        for (Affected_Device__c a : [
            SELECT Account__c, Status__c
            FROM Affected_Device__c
            WHERE Recall__c IN :recallIds AND Account__c IN :accountIds
        ]) {
            totalByAccount.put(a.Account__c, (totalByAccount.containsKey(a.Account__c) ? totalByAccount.get(a.Account__c) : 0) + 1);
            if (a.Status__c == 'Open') {
                openByAccount.put(a.Account__c, (openByAccount.containsKey(a.Account__c) ? openByAccount.get(a.Account__c) : 0) + 1);
            }
        }
        for (Recall_Customer__c r : rcuInsert) {
            r.Device_Total__c = totalByAccount.containsKey(r.Account__c) ? totalByAccount.get(r.Account__c) : 0;
            r.Device_Open__c = openByAccount.containsKey(r.Account__c) ? openByAccount.get(r.Account__c) : 0;
        }
        for (Recall_Customer__c r : rcuUpdate) {
            r.Device_Total__c = totalByAccount.containsKey(r.Account__c) ? totalByAccount.get(r.Account__c) : r.Device_Total__c;
            r.Device_Open__c = openByAccount.containsKey(r.Account__c) ? openByAccount.get(r.Account__c) : r.Device_Open__c;
        }
    }
}
