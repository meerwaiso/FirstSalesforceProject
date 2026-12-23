/**
 * SCRUM-553 Demo Reservation: the conflict engine, the AC4 permission gate and
 * the AC5 pickup flow.
 *
 * before insert (AC1-3): one bulk device query per save (house LoanRecordGuard
 * shape), a written-off device is refused, missing/inverted dates are refused,
 * and a period overlapping a Reserved reservation or an open loan on the same
 * device is refused with the counterpart's name and "until when" (dd.mm.yyyy,
 * house historyDate substring shape). Batch-local double booking is caught by
 * an in-batch map, not a re-query (house openInBatch).
 *
 * before update (AC4): moving or cancelling (status change, or date change on a
 * Reserved record) is allowed only for the reserving colleague or a holder of
 * the marker PS SCRUM468_Writeoff (team-lead discriminator, house
 * DemoDevicWriteoffGuard). A move re-runs the AC2 conflict check for the new
 * period, excluding the record itself. Only Reserved may transition; Released
 * is reachable only through batchContext (No-Show batch, house Engine-Space).
 *
 * after update (AC5): Reserved -> Picked_Up creates the loan from the
 * reservation data. Order matters: the user's DML already flipped the status
 * to Picked_Up before this trigger runs, so the AC6 overlap query inside
 * LoanRecordGuard (filter Status = 'Reserved') does not see this record and
 * does not block the loan born from it. The device is set to Lent_Out by the
 * EXISTING LoanRecordGuard.handleAfterInsert (unchanged, AC12); the loan link
 * is written back on a FRESH sObject afterwards.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
public class DemoReservationGuard {

    /** Set by DemoReservationNoShowBatch around its DML so the Released
     *  transition passes the AC4 gate (house Engine-Space pattern). */
    public static Boolean batchContext = false;

    private static final String TEAM_LEAD_MARKER_PS = 'SCRUM468_Writeoff';
    private static final String ST_RESERVED = 'Reserved';
    private static final String ST_PICKED_UP = 'Picked_Up';
    private static final String ST_CANCELLED = 'Cancelled';
    private static final String ST_RELEASED = 'Released';
    private static final String ST_WRITTEN_OFF = 'Written_Off';

    public static void handleBeforeInsert(List<Demo_Reservation__c> newRecords) {
        Set<Id> deviceIds = new Set<Id>();
        Set<Id> customerIds = new Set<Id>();
        Date minStart = null;
        Date maxEnd = null;
        for (Demo_Reservation__c r : newRecords) {
            if (r.Reservation_Device__c != null) {
                deviceIds.add(r.Reservation_Device__c);
            }
            if (r.Reservation_Customer__c != null) {
                customerIds.add(r.Reservation_Customer__c);
            }
            if (r.Reservation_Start_Date__c != null && r.Reservation_End_Date__c != null) {
                if (minStart == null || r.Reservation_Start_Date__c < minStart) {
                    minStart = r.Reservation_Start_Date__c;
                }
                if (maxEnd == null || r.Reservation_End_Date__c > maxEnd) {
                    maxEnd = r.Reservation_End_Date__c;
                }
            }
        }
        if (deviceIds.isEmpty()) {
            return;
        }
        // One bulk device query per save (house LoanRecordGuard).
        Map<Id, Demo_Devic__c> devices = new Map<Id, Demo_Devic__c>();
        for (Demo_Devic__c d : [SELECT Id, Name, Status__c FROM Demo_Devic__c WHERE Id IN :deviceIds]) {
            devices.put(d.Id, d);
        }
        Map<Id, String> customerNames = new Map<Id, String>();
        if (!customerIds.isEmpty()) {
            for (Account a : [SELECT Id, Name FROM Account WHERE Id IN :customerIds]) {
                customerNames.put(a.Id, a.Name);
            }
        }
        // Conflict queries (AC1/AC2/AC6 side): only when a real period exists.
        List<Demo_Reservation__c> clashing = new List<Demo_Reservation__c>();
        List<Loan_Record__c> openLoans = new List<Loan_Record__c>();
        if (minStart != null && maxEnd != null) {
            clashing = [SELECT Id, Reservation_Device__c, Reservation_Customer__c, Reservation_Colleague__c,
                               Reservation_Start_Date__c, Reservation_End_Date__c
                        FROM Demo_Reservation__c
                        WHERE Reservation_Device__c IN :deviceIds
                          AND Reservation_Status__c = :ST_RESERVED
                          AND Reservation_Start_Date__c <= :maxEnd
                          AND Reservation_End_Date__c >= :minStart];
            openLoans = [SELECT Id, Loan_Devic__c, Loan_Customer__c, Loan_Colleague__c,
                                Loan_Start_Datum__c, Loan_Due_Datum__c
                         FROM Loan_Record__c
                         WHERE Loan_Devic__c IN :deviceIds
                           AND Loan_Is_Open__c = TRUE
                           AND Loan_Start_Datum__c <= :maxEnd
                           AND (Loan_Due_Datum__c >= :minStart OR Loan_Due_Datum__c = NULL)];
        }
        Map<Id, String> colleagueNames = new Map<Id, String>();
        Set<Id> colleagueIds = new Set<Id>();
        for (Demo_Reservation__c r : clashing) {
            if (r.Reservation_Colleague__c != null) {
                colleagueIds.add(r.Reservation_Colleague__c);
            }
        }
        for (Loan_Record__c l : openLoans) {
            if (l.Loan_Colleague__c != null) {
                colleagueIds.add(l.Loan_Colleague__c);
            }
        }
        if (!colleagueIds.isEmpty()) {
            for (User u : [SELECT Id, Name FROM User WHERE Id IN :colleagueIds]) {
                colleagueNames.put(u.Id, u.Name);
            }
        }
        Id currentUserId = UserInfo.getUserId();
        // Batch-local double booking: device -> new periods in this save (house openInBatch).
        Map<Id, List<Demo_Reservation__c>> inBatch = new Map<Id, List<Demo_Reservation__c>>();
        for (Demo_Reservation__c r : newRecords) {
            if (r.Reservation_Device__c == null) {
                r.addError('Demo Reservation: a reservation must name the device it is for (Reservation_Device__c is blank).');
                continue;
            }
            Demo_Devic__c device = devices.get(r.Reservation_Device__c);
            if (device == null) {
                r.addError('Demo Reservation: the reservation names a device that does not exist - a reservation needs a real device.');
                continue;
            }
            if (device.Status__c == ST_WRITTEN_OFF) {
                r.addError('Demo Reservation: device ' + device.Name + ' is written off and can never be reserved again.');
                continue;
            }
            if (r.Reservation_Customer__c == null) {
                r.addError('Demo Reservation: a reservation must name the customer it is for (Reservation_Customer__c is blank).');
                continue;
            }
            if (r.Reservation_Start_Date__c == null || r.Reservation_End_Date__c == null) {
                r.addError('Demo Reservation: a reservation needs both a start and an end date.');
                continue;
            }
            if (r.Reservation_Start_Date__c > r.Reservation_End_Date__c) {
                r.addError('Demo Reservation: the start date must not be after the end date.');
                continue;
            }
            // AC2: clash against stored Reserved reservations.
            for (Demo_Reservation__c c : clashing) {
                if (c.Reservation_Device__c == r.Reservation_Device__c
                    && overlaps(c, r.Reservation_Start_Date__c, r.Reservation_End_Date__c)) {
                    String who = colleagueNames.containsKey(c.Reservation_Colleague__c)
                        ? colleagueNames.get(c.Reservation_Colleague__c)
                        : 'a colleague not in this save';
                    String forWhom = customerNames.containsKey(c.Reservation_Customer__c)
                        ? customerNames.get(c.Reservation_Customer__c)
                        : 'a customer';
                    r.addError('Demo Reservation: device ' + device.Name + ' is already reserved by ' + who
                        + ' for ' + forWhom + ' until ' + historyDate(c.Reservation_End_Date__c)
                        + ' - pick another period or another device.');
                    break;
                }
            }
            // AC2/AC6 side: clash against open loans.
            for (Loan_Record__c l : openLoans) {
                if (l.Loan_Devic__c == r.Reservation_Device__c && loanOverlaps(l, r)) {
                    String who = colleagueNames.containsKey(l.Loan_Colleague__c)
                        ? colleagueNames.get(l.Loan_Colleague__c)
                        : 'a colleague not in this save';
                    String forWhom = customerNames.containsKey(l.Loan_Customer__c)
                        ? customerNames.get(l.Loan_Customer__c)
                        : 'a customer';
                    String until = l.Loan_Due_Datum__c != null
                        ? ' until ' + historyDate(l.Loan_Due_Datum__c)
                        : ' (no due date on record)';
                    r.addError('Demo Reservation: device ' + device.Name + ' is on loan by ' + who
                        + ' to ' + forWhom + until
                        + ' - pick another period or another device.');
                    break;
                }
            }
            // Batch-local double booking among the new records themselves.
            List<Demo_Reservation__c> sameDevice = inBatch.get(r.Reservation_Device__c);
            if (sameDevice == null) {
                sameDevice = new List<Demo_Reservation__c>();
                inBatch.put(r.Reservation_Device__c, sameDevice);
            }
            for (Demo_Reservation__c other : sameDevice) {
                if (overlaps(other.Reservation_Start_Date__c, other.Reservation_End_Date__c,
                             r.Reservation_Start_Date__c, r.Reservation_End_Date__c)) {
                    r.addError('Demo Reservation: device ' + device.Name + ' is already reserved in this same save '
                        + '(' + other.Name + ') - two reservations of one save may not overlap.');
                    break;
                }
            }
            sameDevice.add(r);
            // The colleague is the saving user unless the caller named one explicitly.
            if (r.Reservation_Colleague__c == null) {
                r.Reservation_Colleague__c = currentUserId;
            }
        }
    }

    public static void handleBeforeUpdate(List<Demo_Reservation__c> newRecords, Map<Id, Demo_Reservation__c> oldMap) {
        Boolean needsGate = false;
        Boolean releasedOnly = true;
        for (Demo_Reservation__c r : newRecords) {
            Demo_Reservation__c before = oldMap.get(r.Id);
            if (before == null) {
                continue;
            }
            String oldStatus = before.Reservation_Status__c;
            String newStatus = r.Reservation_Status__c;
            Boolean statusChanged = newStatus != oldStatus;
            Boolean datesChanged = before.Reservation_Start_Date__c != r.Reservation_Start_Date__c
                || before.Reservation_End_Date__c != r.Reservation_End_Date__c;
            // Terminal states are terminal: any change on them is refused.
            if (oldStatus != ST_RESERVED && (statusChanged || datesChanged)) {
                r.addError('Demo Reservation: a reservation that is ' + oldStatus + ' can no longer be changed.');
                continue;
            }
            if (!statusChanged && !datesChanged) {
                continue;
            }
            // Status transitions: only Reserved may move, and only to the two
            // human outcomes - Released is the no-show batch's alone.
            if (statusChanged) {
                if (newStatus == ST_RELEASED) {
                    if (!batchContext) {
                        r.addError('Demo Reservation: Released is set automatically when a reservation is not picked up in time - it cannot be set by hand.');
                    }
                    continue;
                }
                if (newStatus != ST_PICKED_UP && newStatus != ST_CANCELLED) {
                    r.addError('Demo Reservation: a reservation may only move to Picked_Up or Cancelled.');
                    continue;
                }
            }
            needsGate = true;
            releasedOnly = false;
        }
        if (!needsGate || batchContext) {
            return;
        }
        Id runningUserId = UserInfo.getUserId();
        Boolean markerHolder = false; // lazily resolved: one PSA query per save at most
        for (Demo_Reservation__c r : newRecords) {
            Demo_Reservation__c before = oldMap.get(r.Id);
            if (before == null || before.Reservation_Status__c != ST_RESERVED) {
                continue; // terminal states were refused above or the record is untouched
            }
            if (r.Reservation_Colleague__c == runningUserId) {
                continue; // the reserving colleague may always move or cancel
            }
            if (!markerHolder) {
                markerHolder = holdsMarker();
            }
            if (!markerHolder) {
                r.addError('Demo Reservation: only the reserving colleague or a sales team lead ('
                    + TEAM_LEAD_MARKER_PS + ') may move or cancel a reservation.');
            }
        }
        // AC4 move: re-run the conflict check for the new period.
        recheckMovedPeriods(newRecords, oldMap);
    }

    public static void handleAfterUpdate(List<Demo_Reservation__c> newRecords, Map<Id, Demo_Reservation__c> oldMap) {
        List<Demo_Reservation__c> pickedUp = new List<Demo_Reservation__c>();
        for (Demo_Reservation__c r : newRecords) {
            Demo_Reservation__c before = oldMap.get(r.Id);
            if (before != null && before.Reservation_Status__c == ST_RESERVED
                && r.Reservation_Status__c == ST_PICKED_UP) {
                pickedUp.add(r);
            }
        }
        if (pickedUp.isEmpty()) {
            return;
        }
        List<Loan_Record__c> loans = new List<Loan_Record__c>();
        for (Demo_Reservation__c r : pickedUp) {
            loans.add(new Loan_Record__c(
                Loan_Devic__c = r.Reservation_Device__c,
                Loan_Customer__c = r.Reservation_Customer__c,
                Loan_Colleague__c = r.Reservation_Colleague__c,
                Loan_Start_Datum__c = Date.today(),
                Loan_Due_Datum__c = r.Reservation_End_Date__c));
        }
        // LoanRecordGuard.handleBeforeInsert (AC6) does not see this reservation:
        // its status flip already ran in the user's DML, so the record is
        // Picked_Up, not Reserved, when the overlap query looks.
        insert loans;
        List<Demo_Reservation__c> linkBack = new List<Demo_Reservation__c>();
        for (Integer i = 0; i < pickedUp.size(); i++) {
            linkBack.add(new Demo_Reservation__c(Id = pickedUp[i].Id, Reservation_Loan__c = loans[i].Id));
        }
        update linkBack;
    }

    private static Boolean overlaps(Date aStart, Date aEnd, Date bStart, Date bEnd) {
        return aStart <= bEnd && bStart <= aEnd;
    }

    private static Boolean overlaps(Demo_Reservation__c stored, Date bStart, Date bEnd) {
        return stored.Reservation_Start_Date__c <= bEnd && bStart <= stored.Reservation_End_Date__c;
    }

    private static Boolean loanOverlaps(Loan_Record__c loan, Demo_Reservation__c r) {
        Date loanStart = loan.Loan_Start_Datum__c != null ? loan.Loan_Start_Datum__c : Date.today();
        Date loanEnd = loan.Loan_Due_Datum__c;
        if (loanEnd == null) {
            // An open loan without a due date blocks until it is returned.
            return loanStart <= r.Reservation_End_Date__c;
        }
        return loanStart <= r.Reservation_End_Date__c && r.Reservation_Start_Date__c <= loanEnd;
    }

    private static void recheckMovedPeriods(List<Demo_Reservation__c> newRecords, Map<Id, Demo_Reservation__c> oldMap) {
        Set<Id> deviceIds = new Set<Id>();
        Date minStart = null;
        Date maxEnd = null;
        for (Demo_Reservation__c r : newRecords) {
            Demo_Reservation__c before = oldMap.get(r.Id);
            if (before == null || !movedPeriod(before, r)) {
                continue;
            }
            if (r.Reservation_Device__c != null) {
                deviceIds.add(r.Reservation_Device__c);
            }
            if (r.Reservation_Start_Date__c != null && r.Reservation_End_Date__c != null) {
                if (minStart == null || r.Reservation_Start_Date__c < minStart) {
                    minStart = r.Reservation_Start_Date__c;
                }
                if (maxEnd == null || r.Reservation_End_Date__c > maxEnd) {
                    maxEnd = r.Reservation_End_Date__c;
                }
            }
        }
        if (deviceIds.isEmpty() || minStart == null || maxEnd == null) {
            return;
        }
        List<Demo_Reservation__c> clashing = [SELECT Id, Reservation_Device__c, Reservation_Customer__c,
                                                     Reservation_Colleague__c, Reservation_Start_Date__c, Reservation_End_Date__c
                                              FROM Demo_Reservation__c
                                              WHERE Reservation_Device__c IN :deviceIds
                                                AND Reservation_Status__c = :ST_RESERVED
                                                AND Reservation_Start_Date__c <= :maxEnd
                                                AND Reservation_End_Date__c >= :minStart];
        List<Loan_Record__c> openLoans = [SELECT Id, Loan_Devic__c, Loan_Customer__c, Loan_Colleague__c,
                                                 Loan_Start_Datum__c, Loan_Due_Datum__c
                                          FROM Loan_Record__c
                                          WHERE Loan_Devic__c IN :deviceIds
                                            AND Loan_Is_Open__c = TRUE
                                            AND Loan_Start_Datum__c <= :maxEnd
                                            AND (Loan_Due_Datum__c >= :minStart OR Loan_Due_Datum__c = NULL)];
        if (clashing.isEmpty() && openLoans.isEmpty()) {
            return;
        }
        Set<Id> colleagueIds = new Set<Id>();
        for (Demo_Reservation__c r : clashing) {
            if (r.Reservation_Colleague__c != null) {
                colleagueIds.add(r.Reservation_Colleague__c);
            }
        }
        for (Loan_Record__c l : openLoans) {
            if (l.Loan_Colleague__c != null) {
                colleagueIds.add(l.Loan_Colleague__c);
            }
        }
        Map<Id, String> colleagueNames = new Map<Id, String>();
        for (User u : [SELECT Id, Name FROM User WHERE Id IN :colleagueIds]) {
            colleagueNames.put(u.Id, u.Name);
        }
        Set<Id> customerIds = new Set<Id>();
        for (Demo_Reservation__c r : clashing) {
            if (r.Reservation_Customer__c != null) {
                customerIds.add(r.Reservation_Customer__c);
            }
        }
        for (Loan_Record__c l : openLoans) {
            if (l.Loan_Customer__c != null) {
                customerIds.add(l.Loan_Customer__c);
            }
        }
        Map<Id, String> customerNames = new Map<Id, String>();
        for (Account a : [SELECT Id, Name FROM Account WHERE Id IN :customerIds]) {
            customerNames.put(a.Id, a.Name);
        }
        Map<Id, Demo_Devic__c> devices = new Map<Id, Demo_Devic__c>();
        for (Demo_Devic__c d : [SELECT Id, Name FROM Demo_Devic__c WHERE Id IN :deviceIds]) {
            devices.put(d.Id, d);
        }
        for (Demo_Reservation__c r : newRecords) {
            Demo_Reservation__c before = oldMap.get(r.Id);
            if (before == null || !movedPeriod(before, r)) {
                continue;
            }
            for (Demo_Reservation__c c : clashing) {
                if (c.Id == r.Id) {
                    continue; // never clash with itself
                }
                if (c.Reservation_Device__c == r.Reservation_Device__c
                    && overlaps(c, r.Reservation_Start_Date__c, r.Reservation_End_Date__c)) {
                    String who = colleagueNames.containsKey(c.Reservation_Colleague__c)
                        ? colleagueNames.get(c.Reservation_Colleague__c) : 'a colleague';
                    String forWhom = customerNames.containsKey(c.Reservation_Customer__c)
                        ? customerNames.get(c.Reservation_Customer__c) : 'a customer';
                    r.addError('Demo Reservation: device ' + devices.get(r.Reservation_Device__c).Name
                        + ' is already reserved by ' + who + ' for ' + forWhom
                        + ' until ' + historyDate(c.Reservation_End_Date__c) + ' in the new period.');
                    break;
                }
            }
            for (Loan_Record__c l : openLoans) {
                if (l.Loan_Devic__c == r.Reservation_Device__c && loanOverlaps(l, r)) {
                    String who = colleagueNames.containsKey(l.Loan_Colleague__c)
                        ? colleagueNames.get(l.Loan_Colleague__c) : 'a colleague';
                    String forWhom = customerNames.containsKey(l.Loan_Customer__c)
                        ? customerNames.get(l.Loan_Customer__c) : 'a customer';
                    String until = l.Loan_Due_Datum__c != null
                        ? ' until ' + historyDate(l.Loan_Due_Datum__c) : ' (no due date on record)';
                    r.addError('Demo Reservation: device ' + devices.get(r.Reservation_Device__c).Name
                        + ' is on loan by ' + who + ' to ' + forWhom + until + ' in the new period.');
                    break;
                }
            }
        }
    }

    private static Boolean movedPeriod(Demo_Reservation__c before, Demo_Reservation__c after) {
        return before.Reservation_Start_Date__c != after.Reservation_Start_Date__c
            || before.Reservation_End_Date__c != after.Reservation_End_Date__c;
    }

    private static Boolean holdsMarker() {
        List<PermissionSet> marker = [SELECT Id FROM PermissionSet WHERE Name = :TEAM_LEAD_MARKER_PS LIMIT 1];
        if (marker.isEmpty()) {
            return false;
        }
        Set<Id> runningUser = new Set<Id>{ UserInfo.getUserId() };
        List<PermissionSetAssignment> mine = [
            SELECT Id FROM PermissionSetAssignment
            WHERE PermissionSetId = :marker[0].Id AND AssigneeId IN :runningUser
        ];
        return !mine.isEmpty();
    }

    private static Boolean isOwnReservation() {
        // Only reached when at least one record needs the gate; the per-record
        // loop above checks ownership record by record.
        return false;
    }

    // dd.mm.yyyy. House shape from LoanRecordGuard.historyDate: Date.toString()
    // yields ISO 'yyyy-MM-dd'; substring re-arrange is the form that compiles.
    private static String historyDate(Date d) {
        String iso = String.valueOf(d);
        return iso.substring(8, 10) + '.' + iso.substring(5, 7) + '.' + iso.substring(0, 4);
    }
}
