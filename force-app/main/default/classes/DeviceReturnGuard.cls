/**
 * SCRUM-587 Customer returns: guards for the status machine and the entry rules.
 *
 * House shape RecallEntryGuard / RecallSystemGuard (SCRUM-564): one concern
 * per guard class, so the manager rule is isolatable in tests.
 *
 * - Device <-> customer: only devices really delivered to this customer
 *   (Device__r.Customer__c == Account__c). ADR-4: save-time guard, no
 *   lookup filter (a filter cannot check a field of the source record).
 * - One open return per device (AC2).
 * - Status machine (ADR-5): Angekuendigt -> Eingetroffen -> Pruefung ->
 *   Entschieden; Storniert only from Angekuendigt (cancel before arrival).
 *   No skipping, no backward steps. Entschieden/Storniert are terminal.
 * - Field lock: a decided (or cancelled) return cannot be changed.
 *
 * Errors go through addError (house rule: never System.assert in production).
 *
 * Sharing: WITHOUT sharing (Review-Befund PR #327 / AC2). The uniqueness
 * invariant "one open return per device" is a data-integrity rule and must
 * see every open return — on OWD Private a with-sharing guard lets user B
 * create a duplicate that user A already owns. FLS still applies and is
 * satisfied: Device__c is required (FLS-exempt), Is_Open__c is readable in
 * every granting PS. House pattern: RecallDeadlineService / SCRUM428
 * (automation context).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public without sharing class DeviceReturnGuard {

    public static final String ST_ANGEKUENDIGT = 'Angekuendigt';
    public static final String ST_EINGETROFFEN = 'Eingetroffen';
    public static final String ST_PRUEFUNG = 'Pruefung';
    public static final String ST_ENTSCHIEDEN = 'Entschieden';
    public static final String ST_STORNIERT = 'Storniert';

    /** Allowed next status per current status (ADR-5). Terminal = no entry. */
    private static final Map<String, Set<String>> TRANSITIONS = buildTransitions();

    private static Map<String, Set<String>> buildTransitions() {
        Map<String, Set<String>> m = new Map<String, Set<String>>();
        m.put(ST_ANGEKUENDIGT, new Set<String>{ ST_EINGETROFFEN, ST_STORNIERT });
        m.put(ST_EINGETROFFEN, new Set<String>{ ST_PRUEFUNG });
        m.put(ST_PRUEFUNG, new Set<String>{ ST_ENTSCHIEDEN });
        return m;
    }

    public static Boolean isTerminal(String status) {
        return status == ST_ENTSCHIEDEN || status == ST_STORNIERT;
    }

    /**
     * Insert rules: Account__c snapshot from the device, device <-> customer
     * guard, one-open-per-device guard, status must start at Angekuendigt.
     */
    public static void validateInsert(List<Device_Return__c> newRecords) {
        Set<Id> deviceIds = new Set<Id>();
        for (Device_Return__c r : newRecords) {
            if (r.Device__c != null) {
                deviceIds.add(r.Device__c);
            }
        }

        Map<Id, Delivered_Device__c> deviceById = new Map<Id, Delivered_Device__c>();
        if (!deviceIds.isEmpty()) {
            for (Delivered_Device__c d : [
                SELECT Id, Customer__c, Delivery_Date__c
                FROM Delivered_Device__c
                WHERE Id IN :deviceIds
            ]) {
                deviceById.put(d.Id, d);
            }
        }

        // One open return per device (AC2): existing open returns for the
        // touched devices, plus an in-batch seen-set (house RecallCustomerHandler).
        Map<Id, Device_Return__c> openByDevice = new Map<Id, Device_Return__c>();
        if (!deviceIds.isEmpty()) {
            for (Device_Return__c o : [
                SELECT Id, Name, Device__c
                FROM Device_Return__c
                WHERE Device__c IN :deviceIds
                  AND Is_Open__c = true
            ]) {
                openByDevice.put(o.Device__c, o);
            }
        }

        Set<Id> seenInBatch = new Set<Id>();
        for (Device_Return__c r : newRecords) {
            // Status machine starts at Angekuendigt (AC1).
            if (r.Status__c != null && r.Status__c != ST_ANGEKUENDIGT) {
                r.addError('SCRUM-587: eine neue Rücksendung starts im Schritt '
                    + ST_ANGEKUENDIGT + '.');
            }

            Delivered_Device__c device = deviceById.get(r.Device__c);

            // Device <-> customer (ADR-4). Account__c is the system snapshot
            // from the device; an explicitly set Account__c (account context)
            // must match the device's customer.
            if (device != null && r.Account__c != null
                    && device.Customer__c != r.Account__c) {
                r.addError('SCRUM-587: das Gerät wurde nicht an diesen Kunden '
                    + 'ausgeliefert — nur Geräte dieses Kunden wählbar.');
                continue;
            }

            // One open return per device.
            Device_Return__c open = openByDevice.get(r.Device__c);
            if (open != null) {
                r.addError('SCRUM-587: für dieses Gerät gibt es bereits eine '
                    + 'offene Rücksendung (' + open.Name + ').');
            } else if (seenInBatch.contains(r.Device__c)) {
                r.addError('SCRUM-587: für dieses Gerät gibt es bereits eine '
                    + 'offene Rücksendung in diesem Batch.');
            }
            seenInBatch.add(r.Device__c);
        }
    }

    /**
     * Update rules: field lock on terminal states, status machine, no
     * skipping, cancel only before arrival, Account__c immutable.
     */
    public static void validateUpdate(List<Device_Return__c> newRecords,
            Map<Id, Device_Return__c> oldMap) {
        for (Device_Return__c r : newRecords) {
            Device_Return__c before = oldMap.get(r.Id);
            if (before == null) {
                continue;
            }

            // Terminal lock: decided / cancelled cannot be changed (AC3).
            if (isTerminal(before.Status__c)) {
                r.addError('SCRUM-587: die Rücksendung ist '
                    + before.Status__c + ' und kann nicht mehr geändert werden.');
                continue;
            }

            // Account__c is the system snapshot — immutable.
            if (before.Account__c != r.Account__c) {
                r.addError('SCRUM-587: der Kunde einer Rücksendung kann nicht '
                    + 'geändert werden.');
            }

            // Device immutable after creation (the return belongs to this device).
            if (before.Device__c != r.Device__c) {
                r.addError('SCRUM-587: das Gerät einer Rücksendung kann nicht '
                    + 'geändert werden.');
            }

            // Arrival_Date__c is system-written; user edits rejected.
            if (before.Arrival_Date__c != r.Arrival_Date__c) {
                r.addError('SCRUM-587: das Ankunftsdatum wird vom System '
                    + 'gesetzt und kann nicht geändert werden.');
            }

            String statusFrom = before.Status__c;
            String statusTo = r.Status__c;
            if (statusFrom == statusTo) {
                continue;
            }

            // Cancel only while the device has not arrived (AC3).
            if (statusTo == ST_STORNIERT) {
                if (statusFrom != ST_ANGEKUENDIGT) {
                    r.addError('SCRUM-587: stornieren ist nur möglich, solange '
                        + 'das Gerät nicht eingetroffen ist.');
                }
                continue;
            }

            Set<String> allowed = TRANSITIONS.get(statusFrom);
            if (allowed == null || !allowed.contains(statusTo)) {
                r.addError('SCRUM-587: Schritt ' + statusFrom + ' kann nicht direkt '
                    + 'nach ' + statusTo + ' — Schritte dürfen nicht übersprungen '
                    + 'oder zurückgesprungen werden.');
            }
        }
    }
}