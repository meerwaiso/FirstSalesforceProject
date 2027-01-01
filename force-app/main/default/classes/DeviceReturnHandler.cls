/**
 * SCRUM-587 Customer returns: trigger handler.
 *
 * before insert: Account__c snapshot from Device__r.Customer__c; guards
 *   (device <-> customer, one open per device, status start) — ADR-4/5.
 * before update: status machine, field lock on Entschieden/Storniert,
 *   system timestamps (Arrival_Date__c + Deadline_At__c on arrival,
 *   Decided_At__c/Decided_By__c on decision), manager guard for
 *   Erstattung/Austausch on late or customer-fault returns (ADR-6).
 * after insert/update: DeviceReturnSharingService.syncShares (ADR-7).
 *
 * Recursion protection: static boolean (house 565) — the batch's flag
 * update re-enters after update; the sync is then skipped (idempotent).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public with sharing class DeviceReturnHandler {

    private static Boolean running = false;

    public static void handleBeforeInsert(List<Device_Return__c> newRecords) {
        // Account__c snapshot from the device (system-written, ADR-8 note:
        // required fields carry no FLS entry, so this write needs none).
        Set<Id> deviceIds = new Set<Id>();
        for (Device_Return__c r : newRecords) {
            if (r.Device__c != null) { deviceIds.add(r.Device__c); }
        }
        Map<Id, Delivered_Device__c> deviceById = new Map<Id, Delivered_Device__c>();
        if (!deviceIds.isEmpty()) {
            for (Delivered_Device__c d : [
                SELECT Id, Customer__c FROM Delivered_Device__c WHERE Id IN :deviceIds
            ]) {
                deviceById.put(d.Id, d);
            }
        }
        for (Device_Return__c r : newRecords) {
            if (r.Account__c == null && r.Device__c != null) {
                Delivered_Device__c d = deviceById.get(r.Device__c);
                if (d != null) { r.Account__c = d.Customer__c; }
            }
        }
        DeviceReturnGuard.validateInsert(newRecords);
    }

    public static void handleBeforeUpdate(List<Device_Return__c> newRecords,
            Map<Id, Device_Return__c> oldMap) {
        DeviceReturnGuard.validateUpdate(newRecords, oldMap);

        // System timestamps on the status machine (only for records the
        // guard did not reject — addError records still carry field changes).
        Set<Id> decidedIds = new Set<Id>();
        Set<Id> decidedDeviceIds = new Set<Id>();
        for (Device_Return__c r : newRecords) {
            Device_Return__c before = oldMap.get(r.Id);
            if (before == null || before.Status__c == r.Status__c) { continue; }
            if (r.Status__c == DeviceReturnGuard.ST_EINGETROFFEN) {
                r.Arrival_Date__c = Date.today();
                r.Deadline_At__c = DeviceReturnDeadlineService.deadlineFromArrival(r.Arrival_Date__c);
            }
            if (r.Status__c == DeviceReturnGuard.ST_ENTSCHIEDEN) {
                if (r.Decision__c == null) {
                    r.addError('SCRUM-587: bitte eine Entscheidung wählen '
                        + '(Erstattung, Austausch oder Ablehnung).');
                    continue;
                }
                r.Decided_At__c = System.now();
                r.Decided_By__c = UserInfo.getUserId();
                // Late flag: the formula value is not reliably populated in
                // before context — recompute from the device's delivery date.
                decidedIds.add(r.Id);
                if (r.Device__c != null) { decidedDeviceIds.add(r.Device__c); }
            }
        }

        // Manager guard (AC5/AC6): one device query per event, no SOQL in
        // loop. BEFUND (gemessen 2027-01-01, Probe in ac5): a second loop
        // that re-derives "was this an Entschieden transition?" by
        // comparing statuses reads stale state and silently skips the
        // guard — the first loop's `decidedIds` membership is the only
        // reliable signal.
        if (!decidedIds.isEmpty()) {
            Map<Id, Delivered_Device__c> deviceById = new Map<Id, Delivered_Device__c>();
            for (Delivered_Device__c d : [
                SELECT Id, Delivery_Date__c FROM Delivered_Device__c
                WHERE Id IN :decidedDeviceIds
            ]) {
                deviceById.put(d.Id, d);
            }
            for (Device_Return__c r : newRecords) {
                if (!decidedIds.contains(r.Id)) { continue; }
                Boolean isLate = computeLate(r, deviceById.get(r.Device__c));
                DeviceReturnApprovalGuard.assertManagerOnly(r, isLate);
            }
        }
    }

    public static void handleAfterInsert(List<Device_Return__c> newRecords) {
        syncSharesGuarded(newRecords);
    }

    public static void handleAfterUpdate(List<Device_Return__c> newRecords,
            Map<Id, Device_Return__c> oldMap) {
        syncSharesGuarded(newRecords);
    }

    private static void syncSharesGuarded(List<Device_Return__c> records) {
        if (running) { return; }
        running = true;
        try {
            DeviceReturnSharingService.syncShares(records);
        } finally {
            running = false;
        }
    }

    /** Late = notified more than 30 days after delivery (AC4). */
    private static Boolean computeLate(Device_Return__c r, Delivered_Device__c device) {
        if (device == null || device.Delivery_Date__c == null || r.Notification_Date__c == null) {
            return false;
        }
        return device.Delivery_Date__c.addDays(30) < r.Notification_Date__c;
    }
}