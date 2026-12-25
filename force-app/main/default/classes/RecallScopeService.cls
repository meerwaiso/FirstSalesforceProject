/**
 * SCRUM-564 Product Recall: scope evaluation and affected-list generation
 * (AC3 preview, AC4/AC5 start, AC10 scope change / mid-recall move).
 *
 * One scope mode per recall: serial fields filled => inclusive text range,
 * otherwise delivery-date window (RecallHandler validates exactly-one-mode).
 *
 * Governor discipline (design): the device query is ONE SELECT over all
 * products in play, filtered per recall IN MEMORY — no SOQL in loops. The
 * existing RCU/ADP pairs are ONE SELECT each. Inserts are one statement per
 * object; at >10k devices in scope the insert must be chunked (5k limit) —
 * named as the "großer Scope" test case in the developer handoff.
 *
 * Deadline anchor: generated rows count from recall.Started_At__c; rows born
 * from a scope change or a mid-recall move count from the change moment
 * ("neue Deadline ab Scope-Änderung", design AC10).
 *
 * All writes go through RecallSystemGuard (the RCU/ADP triggers reject
 * non-system updates; the mechanism itself must pass).
 *
 * @author developer-agent
 * @date 2026-12-25
 */
public without sharing class RecallScopeService {

    public class Preview {
        public Integer deviceCount { get; set; }
        public Integer customerCount { get; set; }
        public List<String> serials { get; set; }
    }

    /** Inclusive serial range? Both bounds optional; a filled bound counts. */
    public static Boolean isSerialMode(Recall__c recall) {
        return notBlank(recall.Serial_From__c) || notBlank(recall.Serial_To__c);
    }

    private static Boolean notBlank(String s) {
        return s != null && s.trim() != '';
    }

    /** Does the device match the recall scope? Pure in-memory, no org access. */
    public static Boolean matchesScope(Recall__c recall, Delivered_Device__c device) {
        if (recall.Product__c != null && device.Product__c != recall.Product__c) {
            return false;
        }
        if (isSerialMode(recall)) {
            String serial = device.Serial_Number__c;
            if (serial == null) {
                return false;
            }
            if (notBlank(recall.Serial_From__c) && serial < recall.Serial_From__c) {
                return false;
            }
            if (notBlank(recall.Serial_To__c) && serial > recall.Serial_To__c) {
                return false;
            }
            return true;
        }
        Date delivery = device.Delivery_Date__c;
        if (delivery == null) {
            return false;
        }
        if (recall.Delivery_From__c != null && delivery < recall.Delivery_From__c) {
            return false;
        }
        if (recall.Delivery_To__c != null && delivery > recall.Delivery_To__c) {
            return false;
        }
        return true;
    }

    /** AC3 preview: how many devices and customers WOULD be affected. */
    public static Preview preview(Recall__c recall) {
        Preview p = new Preview();
        p.serials = new List<String>();
        p.deviceCount = 0;
        Set<Id> accounts = new Set<Id>();
        if (recall.Product__c == null) {
            p.customerCount = 0;
            return p;
        }
        for (Delivered_Device__c d : [
            SELECT Id, Serial_Number__c, Customer__c, Product__c, Delivery_Date__c
            FROM Delivered_Device__c
            WHERE Product__c = :recall.Product__c
        ]) {
            if (matchesScope(recall, d)) {
                p.deviceCount++;
                if (d.Customer__c != null) {
                    accounts.add(d.Customer__c);
                }
                if (p.serials.size() < 200 && d.Serial_Number__c != null) {
                    p.serials.add(d.Serial_Number__c);
                }
            }
        }
        p.customerCount = accounts.size();
        return p;
    }

    /**
     * Generation at approval (and delta at scope change while Approved):
     * one device query over the recalls' products, one existing-RCU query,
     * one existing-ADP query, then one insert per object.
     *
     * @param recallIds      Approved recalls (re)generated
     * @param deadlineAnchor per recall the deadline counts from (Started_At
     *                       for the initial generation, System.now() for a
     *                       delta — "neue Deadline ab Scope-Änderung")
     */
    public static void generate(Map<Id, DateTime> deadlineAnchorByRecall) {
        if (deadlineAnchorByRecall == null || deadlineAnchorByRecall.isEmpty()) {
            return;
        }
        List<Recall__c> recalls = [
            SELECT Id, Name, Product__c, Serial_From__c, Serial_To__c,
                   Delivery_From__c, Delivery_To__c, Severity__c, Started_At__c
            FROM Recall__c
            WHERE Id IN :deadlineAnchorByRecall.keySet()
        ];
        if (recalls.isEmpty()) {
            return;
        }
        Set<Id> productIds = new Set<Id>();
        for (Recall__c r : recalls) {
            if (r.Product__c != null) {
                productIds.add(r.Product__c);
            }
        }
        List<Delivered_Device__c> devices = productIds.isEmpty() ? new List<Delivered_Device__c>() : [
            SELECT Id, Serial_Number__c, Customer__c, Product__c, Delivery_Date__c
            FROM Delivered_Device__c
            WHERE Product__c IN :productIds
        ];

        // Pair -> accounts and devices, built in memory.
        Map<Id, List<Delivered_Device__c>> devicesByRecall = new Map<Id, List<Delivered_Device__c>>();
        Set<Id> allAccountIds = new Set<Id>();
        Set<Id> allDeviceIds = new Set<Id>();
        for (Recall__c r : recalls) {
            List<Delivered_Device__c> matched = new List<Delivered_Device__c>();
            for (Delivered_Device__c d : devices) {
                if (matchesScope(r, d)) {
                    matched.add(d);
                    if (d.Customer__c != null) {
                        allAccountIds.add(d.Customer__c);
                    }
                    allDeviceIds.add(d.Id);
                }
            }
            devicesByRecall.put(r.Id, matched);
        }

        // Existing state: one query per object.
        Map<Id, Recall_Customer__c> existingRcu = new Map<Id, Recall_Customer__c>();
        Map<String, Recall_Customer__c> rcuByKey = new Map<String, Recall_Customer__c>();
        for (Recall_Customer__c r : [
            SELECT Id, Recall__c, Account__c, Status__c, Device_Total__c, Device_Open__c, Deadline_At__c
            FROM Recall_Customer__c
            WHERE Recall__c IN :deadlineAnchorByRecall.keySet()
        ]) {
            existingRcu.put(r.Id, r);
            rcuByKey.put(rcuKey(r.Recall__c, r.Account__c), r);
        }
        Set<Id> existingAdpKeys = new Set<Id>();
        Map<String, Affected_Device__c> adpByKey = new Map<String, Affected_Device__c>();
        for (Affected_Device__c a : [
            SELECT Id, Recall__c, Device__c, Account__c, Status__c
            FROM Affected_Device__c
            WHERE Recall__c IN :deadlineAnchorByRecall.keySet()
        ]) {
            adpByKey.put(adpKey(a.Recall__c, a.Device__c), a);
        }

        List<Recall_Customer__c> rcuInsert = new List<Recall_Customer__c>();
        List<Recall_Customer__c> rcuUpdate = new List<Recall_Customer__c>();
        List<Affected_Device__c> adpInsert = new List<Affected_Device__c>();

        for (Recall__c r : recalls) {
            DateTime anchor = deadlineAnchorByRecall.get(r.Id);
            Integer window = RecallDeadlineService.windowDaysFor(r.Severity__c);
            DateTime deadline = RecallDeadlineService.deadlineFrom(anchor, window);

            // Count matched devices per account for this recall.
            Map<Id, List<Delivered_Device__c>> byAccount = new Map<Id, List<Delivered_Device__c>>();
            for (Delivered_Device__c d : devicesByRecall.get(r.Id)) {
                if (d.Customer__c == null) {
                    continue; // a device without customer cannot be notified
                }
                if (!byAccount.containsKey(d.Customer__c)) {
                    byAccount.put(d.Customer__c, new List<Delivered_Device__c>());
                }
                byAccount.get(d.Customer__c).add(d);
            }

            for (Id accountId : byAccount.keySet()) {
                List<Delivered_Device__c> accountDevices = byAccount.get(accountId);
                String key = rcuKey(r.Id, accountId);
                Recall_Customer__c rcu = rcuByKey.get(key);
                if (rcu == null) {
                    rcu = new Recall_Customer__c(
                        Recall__c = r.Id,
                        Account__c = accountId,
                        Status__c = 'Not_Informed',
                        Deadline_At__c = deadline,
                        Device_Total__c = accountDevices.size(),
                        Device_Open__c = accountDevices.size()
                    );
                    rcuInsert.add(rcu);
                    rcuByKey.put(key, rcu);
                } else {
                    // Existing row: recount totals; a Finished customer with
                    // newly matched devices reopens (AC10).
                    Integer total = 0;
                    Integer open = 0;
                    for (Delivered_Device__c d : accountDevices) {
                        String akey = adpKey(r.Id, d.Id);
                        Affected_Device__c adp = adpByKey.get(akey);
                        if (adp == null) {
                            total++;
                            open++;
                        } else if (adp.Status__c == 'Open') {
                            total++;
                            open++;
                        } else {
                            total++;
                        }
                    }
                    if (rcu.Status__c == 'Finished' && open > 0) {
                        // Reopen: new clock run for the new scope, flags reset.
                        rcu.Status__c = 'Not_Informed';
                        rcu.Deadline_At__c = deadline;
                        rcu.Reminder_Sent_At__c = null;
                        rcu.Escalation_Sent_At__c = null;
                        rcu.Informed_At__c = null;
                        rcu.Informed_By__c = null;
                        rcu.Finished_At__c = null;
                    } else if (rcu.Deadline_At__c == null) {
                        rcu.Deadline_At__c = deadline;
                    }
                    rcu.Device_Total__c = total;
                    rcu.Device_Open__c = open;
                    // Always persist: a delta can change the counts of an
                    // existing, non-Finished customer row (house bug found
                    // 2026-12-25 — the recompute was set in memory but the
                    // row was only queued for reopen / null-deadline cases).
                    rcuUpdate.add(rcu);
                }
                // ADP rows for the matched devices of this account.
                for (Delivered_Device__c d : accountDevices) {
                    String akey = adpKey(r.Id, d.Id);
                    if (adpByKey.containsKey(akey)) {
                        continue; // already snapshotted
                    }
                    adpInsert.add(new Affected_Device__c(
                        Recall__c = r.Id,
                        Device__c = d.Id,
                        Account__c = accountId,
                        Status__c = 'Open'
                    ));
                    adpByKey.put(akey, null); // in-batch uniqueness
                }
            }
        }

        RecallSystemGuard.begin();
        try {
            // Order: RCU first, then ADP (counters were computed in memory).
            // Apex lists are not covariant: cast into List<SObject> for the
            // chunked DML helpers.
            List<SObject> rcuToInsert = new List<SObject>();
            for (Recall_Customer__c r : rcuInsert) { rcuToInsert.add(r); }
            List<SObject> rcuToUpdate = new List<SObject>();
            for (Recall_Customer__c r : rcuUpdate) { rcuToUpdate.add(r); }
            List<SObject> adpToInsert = new List<SObject>();
            for (Affected_Device__c a : adpInsert) { adpToInsert.add(a); }
            insertChunked(rcuToInsert);
            updateChunked(rcuToUpdate);
            insertChunked(adpToInsert);
        } finally {
            RecallSystemGuard.clear();
        }

        // Account danger flag recompute for every touched account.
        if (!allAccountIds.isEmpty()) {
            RecallCustomerHandler.recomputeDangerFlag(allAccountIds);
        }
    }

    /** 5k-per-statement chunking (governor: >10k devices in scope). */
    private static void insertChunked(List<SObject> records) {
        for (List<SObject> part : subLists(records)) {
            insert part;
        }
    }

    private static void updateChunked(List<SObject> records) {
        for (List<SObject> part : subLists(records)) {
            update part;
        }
    }

    private static List<List<SObject>> subLists(List<SObject> records) {
        List<List<SObject>> out = new List<List<SObject>>();
        if (records == null || records.isEmpty()) {
            return out;
        }
        Integer total = records.size();
        for (Integer i = 0; i < total; i += 5000) {
            List<SObject> part = new List<SObject>();
            for (Integer j = i; j < total && j < i + 5000; j++) {
                part.add(records.get(j));
            }
            out.add(part);
        }
        return out;
    }

    public static String rcuKey(Id recallId, Id accountId) {
        return String.valueOf(recallId) + '|' + String.valueOf(accountId);
    }

    public static String adpKey(Id recallId, Id deviceId) {
        return String.valueOf(recallId) + '|' + String.valueOf(deviceId);
    }
}
