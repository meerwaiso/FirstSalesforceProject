/**
 * SCRUM-468 Lend Devices: one loan at a time + never a loan on a written-off device
 * (AC4, AC9 negative half), and the device half of a lending (AC3, AC6 setup).
 *
 * BeforeInsert reads the device state ONCE for the whole batch, so a batch that
 * lends the same device twice is caught by the batch-local Set, not by a per-record
 * re-query. AfterInsert writes the device back in ONE bulk update of FRESH sObjects
 * (Id + the written fields only) - updating the records just read would also try to
 * write Serial_Number__c and Name, which are not writeable that way (SCRUM-459).
 *
 * @author developer-agent
 * @date 2026-11-21
 */
public class LoanRecordGuard {

    public static void handleBeforeInsert(List<Loan_Record__c> newRecords) {
        // SCRUM-468 round 4 (Architect AC7 shape): the history facts column is guard-
        // written Text, not a formula - a formula column does not render in the device
        // history list and the field type cannot be changed in place. Assigned in
        // beforeInsert so it saves with the record and needs no extra DML.
        for (Loan_Record__c loan : newRecords) {
            if (loan.Loan_Due_Datum__c != null) {
                loan.Loan_History_Facts__c = 'open / due ' + historyDate(loan.Loan_Due_Datum__c);
            }
        }
        Set<Id> deviceIds = new Set<Id>();
        Set<Id> customerIds = new Set<Id>();
        for (Loan_Record__c loan : newRecords) {
            if (loan.Loan_Devic__c != null) {
                deviceIds.add(loan.Loan_Devic__c);
            }
            if (loan.Loan_Customer__c != null) {
                customerIds.add(loan.Loan_Customer__c);
            }
        }
        if (deviceIds.isEmpty()) {
            return;
        }
        Map<Id, Demo_Devic__c> devices = new Map<Id, Demo_Devic__c>();
        for (Demo_Devic__c device : [SELECT Id, Name, Status__c, Current_Customer__c FROM Demo_Devic__c WHERE Id IN :deviceIds]) {
            devices.put(device.Id, device);
        }
        Map<Id, String> customerNames = new Map<Id, String>();
        if (!customerIds.isEmpty()) {
            for (Account customer : [SELECT Id, Name FROM Account WHERE Id IN :customerIds]) {
                customerNames.put(customer.Id, customer.Name);
            }
        }
        // SCRUM-553 AC6: a loan may not overlap a Reserved reservation on the
        // same device. Reservations are new with SCRUM-553, so no existing loan
        // insert can trip this check - open legacy loans keep their behaviour
        // exactly (AC12). One bulk query per save, house shape. The pickup flow
        // (DemoReservationGuard afterUpdate) inserts its loan only after the
        // reservation already reads Picked_Up, so it is not self-blocked.
        List<Demo_Reservation__c> blockingReservations = new List<Demo_Reservation__c>();
        if (!deviceIds.isEmpty()) {
            Date minLoanStart = null;
            Date maxLoanEnd = null;
            for (Loan_Record__c loan : newRecords) {
                if (loan.Loan_Start_Datum__c != null && (minLoanStart == null || loan.Loan_Start_Datum__c < minLoanStart)) {
                    minLoanStart = loan.Loan_Start_Datum__c;
                }
                if (loan.Loan_Due_Datum__c != null && (maxLoanEnd == null || loan.Loan_Due_Datum__c > maxLoanEnd)) {
                    maxLoanEnd = loan.Loan_Due_Datum__c;
                }
            }
            if (minLoanStart != null) {
                blockingReservations = [
                    SELECT Id, Reservation_Device__c, Reservation_Colleague__c, Reservation_Customer__c,
                           Reservation_Start_Date__c, Reservation_End_Date__c
                    FROM Demo_Reservation__c
                    WHERE Reservation_Device__c IN :deviceIds
                      AND Reservation_Status__c = 'Reserved'
                      AND Reservation_Start_Date__c <= :maxLoanEnd
                      AND Reservation_End_Date__c >= :minLoanStart];
            }
        }
        Map<Id, String> reservationColleagueNames = new Map<Id, String>();
        if (!blockingReservations.isEmpty()) {
            Set<Id> resColleagueIds = new Set<Id>();
            Set<Id> resCustomerIds = new Set<Id>();
            for (Demo_Reservation__c res : blockingReservations) {
                if (res.Reservation_Colleague__c != null) {
                    resColleagueIds.add(res.Reservation_Colleague__c);
                }
                if (res.Reservation_Customer__c != null) {
                    resCustomerIds.add(res.Reservation_Customer__c);
                }
            }
            for (User u : [SELECT Id, Name FROM User WHERE Id IN :resColleagueIds]) {
                reservationColleagueNames.put(u.Id, u.Name);
            }
            for (Account a : [SELECT Id, Name FROM Account WHERE Id IN :resCustomerIds]) {
                customerNames.put(a.Id, a.Name);
            }
        }
        Id currentUserId = UserInfo.getUserId();
        // Only an OPEN loan claims a device: a device that was returned in this same
        // save may be lent on again, and the fixture batch writes the whole history of
        // one device in one bulk insert (closed loans first, the open one last).
        Set<Id> openInBatch = new Set<Id>();
        for (Loan_Record__c loan : newRecords) {
            if (loan.Loan_Devic__c == null) {
                loan.addError('Lend Devices: a loan record must name the device it is for (Loan_Devic__c is blank).');
                continue;
            }
            Demo_Devic__c device = devices.get(loan.Loan_Devic__c);
            if (device == null) {
                loan.addError('Lend Devices: the loan names a device that does not exist - a loan needs a real device.');
                continue;
            }
            if (device.Status__c == 'Written_Off') {
                loan.addError('Lend Devices: device ' + device.Name + ' is written off and can never be lent out again.');
                continue;
            }
            if (device.Status__c == 'Lent_Out' || openInBatch.contains(device.Id)) {
                String withWhom = customerNames.containsKey(device.Current_Customer__c)
                    ? customerNames.get(device.Current_Customer__c)
                    : 'a customer not in this save';
                loan.addError('Lend Devices: device ' + device.Name + ' is already on loan to ' + withWhom
                    + ' - a device may be with exactly one customer at a time.');
            }
            // SCRUM-553 AC6: refuse a loan whose period overlaps a Reserved
            // reservation on the same device; the text names the reserving
            // colleague and "until when" (AC2 shape).
            for (Demo_Reservation__c res : blockingReservations) {
                if (res.Reservation_Device__c != loan.Loan_Devic__c) {
                    continue;
                }
                Date resStart = res.Reservation_Start_Date__c;
                Date resEnd = res.Reservation_End_Date__c;
                if (resStart == null || resEnd == null) {
                    continue;
                }
                Date loanStart = loan.Loan_Start_Datum__c != null ? loan.Loan_Start_Datum__c : Date.today();
                Boolean overlaps;
                if (loan.Loan_Due_Datum__c == null) {
                    overlaps = loanStart <= resEnd; // open-ended loan blocks until returned
                } else {
                    overlaps = loanStart <= resEnd && loan.Loan_Due_Datum__c >= resStart;
                }
                if (overlaps) {
                    String who = reservationColleagueNames.containsKey(res.Reservation_Colleague__c)
                        ? reservationColleagueNames.get(res.Reservation_Colleague__c)
                        : 'a colleague not in this save';
                    loan.addError('Lend Devices: device ' + device.Name + ' is reserved by ' + who
                        + ' until ' + historyDate(resEnd) + ' - the loan period overlaps the reservation.');
                    break;
                }
            }
            if (loan.Loan_Return_Datum__c == null) {
                openInBatch.add(device.Id);
            }
            // The colleague is the saving user unless the caller named one explicitly.
            if (loan.Loan_Colleague__c == null) {
                loan.Loan_Colleague__c = currentUserId;
            }
        }
    }

    public static void handleAfterInsert(List<Loan_Record__c> newRecords) {
        Map<Id, Loan_Record__c> loanByDevice = new Map<Id, Loan_Record__c>();
        List<Id> deviceIds = new List<Id>();
        for (Loan_Record__c loan : newRecords) {
            if (loan.Loan_Devic__c != null) {
                loanByDevice.put(loan.Loan_Devic__c, loan);
                deviceIds.add(loan.Loan_Devic__c);
            }
        }
        if (loanByDevice.isEmpty()) {
            return;
        }
        List<Demo_Devic__c> updateList = new List<Demo_Devic__c>();
        for (Demo_Devic__c device : [SELECT Id, Name, Current_Customer__c FROM Demo_Devic__c WHERE Id IN :deviceIds]) {
            Loan_Record__c loan = loanByDevice.get(device.Id);
            Demo_Devic__c fresh = new Demo_Devic__c(Id = device.Id, Status__c = 'Lent_Out');
            fresh.Current_Customer__c = loan.Loan_Customer__c;
            fresh.Current_Loan_Colleague__c = loan.Loan_Colleague__c;
            fresh.Current_Loan_Due_Date__c = loan.Loan_Due_Datum__c;
            updateList.add(fresh);
        }
        if (!updateList.isEmpty()) {
            update updateList;
        }
    }

    // dd.mm.yyyy. Measured on Test-Org (apex probe): Date.toString() yields ISO
    // 'yyyy-MM-dd'; Date has no getDay/getMonth/getYear (that is DateTime), and toDateTime()
    // does not exist on Date. Substring re-arrange is the shape that compiles.
    private static String historyDate(Date d) {
        String iso = String.valueOf(d);
        return iso.substring(8, 10) + '.' + iso.substring(5, 7) + '.' + iso.substring(0, 4);
    }
}
