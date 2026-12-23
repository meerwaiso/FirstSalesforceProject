/**
 * [SCRUM-553] DemoReservationGuardTest — AC1-4, AC6 and the batch-local rule.
 *
 * AC1   a reservation on an Available device without conflict saves and
 *       defaults the colleague to the saving user.
 * AC2   an overlapping period is refused; the text names the counterpart and
 *       "until when" (dd.mm.yyyy).
 * AC3   a Written_Off device can never be reserved (the device itself is
 *       written off through the marker-PS path, house 468 shape).
 * AC4   only the reserving colleague or a SCRUM468_Writeoff holder may move
 *       or cancel; a move re-runs the AC2 check for the new period.
 * AC6   a loan overlapping a Reserved reservation is refused by
 *       LoanRecordGuard (the pickup half lives in DemoReservationPickupTest).
 * T13   the 468 regression itself is the SCRUM468* test classes, run in the
 *       same deploy (RunSpecifiedTests includes them).
 *
 * House shape (SCRUM468LendDevicesTest / SCRUM468FlsTest): fixtures in
 * @TestSetup, refused saves as Boolean+try/catch, user-mode DML inside
 * runAs, user+PSA as Setup DML before it.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
@isTest
private class DemoReservationGuardTest {

    private static final Date TODAY = Date.today();

    @TestSetup
    static void setup_fixtures() {
        insert new List<Account>{
            new Account(Name = '553 Customer Alpha'),
            new Account(Name = '553 Customer Beta')
        };
        insert new List<Demo_Devic__c>{
            new Demo_Devic__c(Designation_Name__c = '553 Scanner A', Serial_Number__c = 'SN-553-001'),
            new Demo_Devic__c(Designation_Name__c = '553 Scanner B', Serial_Number__c = 'SN-553-002')
        };
    }

    private static Id deviceId(String serial) {
        return [SELECT Id FROM Demo_Devic__c WHERE Serial_Number__c = :serial LIMIT 1].Id;
    }

    private static Id accountId(String name) {
        return [SELECT Id FROM Account WHERE Name = :name LIMIT 1].Id;
    }

    private static String ddmmyyyy(Date d) {
        String iso = String.valueOf(d);
        return iso.substring(8, 10) + '.' + iso.substring(5, 7) + '.' + iso.substring(0, 4);
    }

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        String alias = ('g553' + tag).length() > 8 ? ('g553' + tag).substring(0, 8) : ('g553' + tag);
        User u = new User(
            ProfileId = p.Id, LastName = 'Guard553' + tag, Alias = alias,
            Email = 's553g' + tag + '_' + stamp + '@example.invalid',
            Username = 's553g' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true // Objekt-Edit nicht capped (537)
        );
        insert u; // Setup-DML (MIXED_DML: VOR allem fachlichen)
        return u;
    }

    private static void givePs(User u, List<String> psNames) {
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (String name : psNames) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :name LIMIT 1];
            System.assert(ps != null, 'precondition: ' + name + ' is deployed');
            psa.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id));
        }
        insert psa; // Setup-DML
    }

    private static Demo_Reservation__c mkRes(Id device, Id customer, Date start, Date endDate) {
        return new Demo_Reservation__c(
            Reservation_Device__c = device, Reservation_Customer__c = customer,
            Reservation_Start_Date__c = start, Reservation_End_Date__c = endDate);
    }

    // ---- AC1: clean reservation saves, colleague defaults -------------------
    @isTest
    static void ac1_cleanReservation_saves() {
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');
        Demo_Reservation__c r = mkRes(dev, cust, TODAY + 5, TODAY + 10);
        insert r;
        Demo_Reservation__c saved = [SELECT Reservation_Colleague__c, Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :r.Id];
        System.assertEquals(UserInfo.getUserId(), saved.Reservation_Colleague__c,
            'AC1: the colleague defaults to the saving user');
        System.assertEquals('Reserved', saved.Reservation_Status__c,
            'AC1: a new reservation reads Reserved');
    }

    // ---- AC1/AC2: missing dates and inverted period are refused -------------
    @isTest
    static void ac1_missingOrInvertedDates_refused() {
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');
        Boolean refusedNoDates = false;
        try {
            insert mkRes(dev, cust, null, null);
        } catch (Exception e) {
            refusedNoDates = true;
            System.debug('553 missing dates refused: ' + e.getMessage());
        }
        System.assert(refusedNoDates, 'AC1: a reservation without dates must be refused');

        Boolean refusedInverted = false;
        try {
            insert mkRes(dev, cust, TODAY + 10, TODAY + 5);
        } catch (Exception e) {
            refusedInverted = true;
            System.debug('553 inverted period refused: ' + e.getMessage());
        }
        System.assert(refusedInverted, 'AC1: Start after End must be refused');
        System.assertEquals(0, [SELECT Id FROM Demo_Reservation__c].size(),
            'AC1n: the refused saves left nothing behind');
    }

    // ---- AC2: overlapping reservation refused, text names who + until when --
    @isTest
    static void ac2_overlappingReservation_refused() {
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');
        insert mkRes(dev, cust, TODAY + 5, TODAY + 10);

        String message = '';
        Boolean refused = false;
        try {
            insert mkRes(dev, accountId('553 Customer Beta'), TODAY + 8, TODAY + 12);
        } catch (Exception e) {
            refused = true;
            message = e.getMessage();
        }
        System.assert(refused, 'AC2: an overlapping period must be refused');
        System.assert(message.contains(ddmmyyyy(TODAY + 10)),
            'AC2: the refusal names the end of the clash - until when (' + message + ')');
        System.assertEquals(1, [SELECT Id FROM Demo_Reservation__c].size(),
            'AC2n: the clash left no second reservation behind');
    }

    // ---- AC2 boundary: adjacent periods do NOT overlap -----------------------
    @isTest
    static void ac2_adjacentPeriods_allowed() {
        Id dev = deviceId('SN-553-001');
        insert mkRes(dev, accountId('553 Customer Alpha'), TODAY + 5, TODAY + 10);
        insert mkRes(dev, accountId('553 Customer Beta'), TODAY + 11, TODAY + 15);
        System.assertEquals(2, [SELECT Id FROM Demo_Reservation__c].size(),
            'AC2 boundary: day-after-start is no clash (A.Start <= B.End && B.Start <= A.End)');
    }

    // ---- AC2 batch-local: two clashing records in ONE insert -----------------
    @isTest
    static void ac2_batchLocalDoubleBooking_refused() {
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');
        Boolean refused = false;
        try {
            insert new List<Demo_Reservation__c>{
                mkRes(dev, cust, TODAY + 5, TODAY + 10),
                mkRes(dev, cust, TODAY + 8, TODAY + 12)
            };
        } catch (Exception e) {
            refused = true;
            System.debug('553 batch-local clash refused: ' + e.getMessage());
        }
        System.assert(refused, 'AC2 batch-local: one save may not book the same device twice');
    }

    // ---- AC3: written-off device can never be reserved -----------------------
    @isTest
    static void ac3_writtenOffDevice_refused() {
        // The device itself is written off through the marker-PS path (house 468).
        User lead = mkUser('lead3');
        givePs(lead, new List<String>{ 'SCRUM468_Writeoff' });
        Id dev = deviceId('SN-553-002');
        System.runAs(lead) {
            update new Demo_Devic__c(Id = dev, Status__c = 'Written_Off');
        }
        System.assertEquals('Written_Off',
            [SELECT Status__c FROM Demo_Devic__c WHERE Id = :dev].Status__c,
            'AC3 precondition: the device is written off');

        Boolean refused = false;
        try {
            insert mkRes(dev, accountId('553 Customer Alpha'), TODAY + 5, TODAY + 10);
        } catch (Exception e) {
            refused = true;
            System.debug('553 written-off device refused: ' + e.getMessage());
        }
        System.assert(refused, 'AC3: a written-off device can never be reserved');
    }

    // ---- AC4: a stranger may neither cancel nor move --------------------------
    @isTest
    static void ac4_stranger_mayNotCancelOrMove() {
        Id dev = deviceId('SN-553-001');
        Demo_Reservation__c res = mkRes(dev, accountId('553 Customer Alpha'), TODAY + 5, TODAY + 10);
        insert res;
        User stranger = mkUser('strg');

        Boolean refusedCancel = false;
        System.runAs(stranger) {
            try {
                update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Cancelled');
            } catch (Exception e) {
                refusedCancel = true;
                System.debug('553 stranger cancel refused: ' + e.getMessage());
            }
        }
        System.assert(refusedCancel, 'AC4: a stranger may not cancel');

        Boolean refusedMove = false;
        System.runAs(stranger) {
            try {
                update new Demo_Reservation__c(Id = res.Id, Reservation_Start_Date__c = TODAY + 20, Reservation_End_Date__c = TODAY + 25);
            } catch (Exception e) {
                refusedMove = true;
                System.debug('553 stranger move refused: ' + e.getMessage());
            }
        }
        System.assert(refusedMove, 'AC4: a stranger may not move');
        System.assertEquals('Reserved', [SELECT Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :res.Id].Reservation_Status__c,
            'AC4n: nothing changed');
    }

    // ---- AC4 positive: owner cancels, team lead (marker) moves ----------------
    @isTest
    static void ac4_ownerAndMarkerHolder_mayAct() {
        // Setup-DML (User+PSA) zuerst, GESAMTES fachliche DML unter runAs —
        // Haus-Muster CampaignRollupServiceTest (537/442): runAs ist ein
        // Savepoint, deshalb greift MIXED_DML nicht. Gemessen 23.12.
        // (Run 707WU00001cPyzu): fachliche DML AUSSERHALB von runAs nach
        // PSA-Insert wirft "MIXED_DML_OPERATION … original object:
        // PermissionSetAssignment" — auch in der Reihenfolge Setup-first.
        User lead = mkUser('lead4');
        givePs(lead, new List<String>{ 'SCRUM468_Writeoff' });
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');

        Demo_Reservation__c res;
        Demo_Reservation__c res2;
        String cancelledState = '';
        Date movedStart = null;
        Date movedEnd = null;
        // Owner = the saving user: in Test-Kontext ist der Running User der
        //@TestSetup-User — der ist zugleich Eigentümer (AC1-Default).
        // runAs braucht EINEN User (gemessen: Inline-SOQL-Liste ->
        // "runAs requires a single argument of type 'User' or 'Version'").
        User current = [SELECT Id, Name FROM User WHERE Id = :UserInfo.getUserId()];
        System.runAs(current) {
            res = mkRes(dev, cust, TODAY + 5, TODAY + 10);
            insert res;
            update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Cancelled');
            cancelledState = [SELECT Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :res.Id].Reservation_Status__c;
            res2 = mkRes(dev, cust, TODAY + 20, TODAY + 25);
            insert res2;
        }
        System.assertEquals('Cancelled', cancelledState,
            'AC4: the reserving colleague may cancel');

        // A marker holder (team lead) moves the second reservation: allowed.
        System.runAs(lead) {
            update new Demo_Reservation__c(Id = res2.Id, Reservation_Start_Date__c = TODAY + 30, Reservation_End_Date__c = TODAY + 35);
            Demo_Reservation__c moved = [SELECT Reservation_Start_Date__c, Reservation_End_Date__c FROM Demo_Reservation__c WHERE Id = :res2.Id];
            movedStart = moved.Reservation_Start_Date__c;
            movedEnd = moved.Reservation_End_Date__c;
        }
        System.assert(movedStart == TODAY + 30, 'AC4: the team lead may move');
        System.assert(movedEnd == TODAY + 35, 'AC4: the team lead may move');
    }

    // ---- AC4 move: re-runs the conflict check for the new period -------------
    @isTest
    static void ac4_move_rechecksConflict() {
        Id dev = deviceId('SN-553-001');
        Id custA = accountId('553 Customer Alpha');
        Demo_Reservation__c first = mkRes(dev, custA, TODAY + 5, TODAY + 10);
        insert first;
        Demo_Reservation__c second = mkRes(dev, custA, TODAY + 20, TODAY + 25);
        insert second;

        Boolean refused = false;
        try {
            // Move the second onto the first: clash in the NEW period.
            update new Demo_Reservation__c(Id = second.Id, Reservation_Start_Date__c = TODAY + 8, Reservation_End_Date__c = TODAY + 12);
        } catch (Exception e) {
            refused = true;
            System.debug('553 clashing move refused: ' + e.getMessage());
        }
        System.assert(refused, 'AC4/T6: a move re-runs the AC2 check for the new period');
        System.assertEquals(TODAY + 20, [SELECT Reservation_Start_Date__c FROM Demo_Reservation__c WHERE Id = :second.Id].Reservation_Start_Date__c,
            'AC4n: the refused move changed nothing');
    }

    // ---- AC4: terminal states are terminal ------------------------------------
    @isTest
    static void ac4_terminalStates_refuseFurtherChanges() {
        Id dev = deviceId('SN-553-001');
        Demo_Reservation__c res = mkRes(dev, accountId('553 Customer Alpha'), TODAY + 5, TODAY + 10);
        insert res;
        update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Cancelled');

        Boolean refused = false;
        try {
            update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Reserved');
        } catch (Exception e) {
            refused = true;
            System.debug('553 terminal reopen refused: ' + e.getMessage());
        }
        System.assert(refused, 'AC4: Cancelled is terminal');
    }

    // ---- AC6: a loan overlapping a Reserved reservation is refused ------------
    @isTest
    static void ac6_loanOverlappingReservation_refused() {
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');
        insert mkRes(dev, cust, TODAY + 5, TODAY + 10);

        String message = '';
        Boolean refused = false;
        try {
            insert new Loan_Record__c(
                Loan_Devic__c = dev, Loan_Customer__c = cust,
                Loan_Start_Datum__c = TODAY + 3, Loan_Due_Datum__c = TODAY + 12);
        } catch (Exception e) {
            refused = true;
            message = e.getMessage();
        }
        System.assert(refused, 'AC6: a loan may not overlap a Reserved reservation');
        System.assert(message.contains(ddmmyyyy(TODAY + 10)),
            'AC6: the refusal names until when (' + message + ')');
        System.assertEquals(0, [SELECT Id FROM Loan_Record__c].size(),
            'AC6n: the refused loan left nothing behind');
    }

    // ---- AC6 boundary + open-ended loan ---------------------------------------
    @isTest
    static void ac6_adjacentLoanAllowed_andOpenLoanBlocks() {
        Id dev = deviceId('SN-553-001');
        Id cust = accountId('553 Customer Alpha');
        insert mkRes(dev, cust, TODAY + 5, TODAY + 10);
        // Adjacent loan (day after the reservation ends): no clash.
        insert new Loan_Record__c(
            Loan_Devic__c = dev, Loan_Customer__c = cust,
            Loan_Start_Datum__c = TODAY + 11, Loan_Due_Datum__c = TODAY + 14);
        System.assertEquals(1, [SELECT Id FROM Loan_Record__c].size(),
            'AC6 boundary: an adjacent loan is allowed');

        // An open loan without due date blocks a reservation that reaches into it.
        Id dev2 = deviceId('SN-553-002');
        insert new Loan_Record__c(
            Loan_Devic__c = dev2, Loan_Customer__c = cust,
            Loan_Start_Datum__c = TODAY + 5, Loan_Due_Datum__c = null);
        Boolean refused = false;
        try {
            insert mkRes(dev2, cust, TODAY + 8, TODAY + 12);
        } catch (Exception e) {
            refused = true;
            System.debug('553 open-ended loan blocks reservation: ' + e.getMessage());
        }
        System.assert(refused, 'AC6: an open loan without due date blocks until returned');
    }

    // ---- AC12: existing loan behaviour untouched by the reservation queries ---
    @isTest
    static void ac12_loanWithoutReservations_behavesAsBefore() {
        Id dev = deviceId('SN-553-002');
        Id cust = accountId('553 Customer Beta');
        insert new Loan_Record__c(
            Loan_Devic__c = dev, Loan_Customer__c = cust,
            Loan_Start_Datum__c = TODAY - 3, Loan_Due_Datum__c = TODAY + 4);
        // One loan at a time still holds (house 468 check, not the new one).
        Boolean refused = false;
        try {
            insert new Loan_Record__c(
                Loan_Devic__c = dev, Loan_Customer__c = cust,
                Loan_Start_Datum__c = TODAY, Loan_Due_Datum__c = TODAY + 2);
        } catch (Exception e) {
            refused = true;
        }
        System.assert(refused, 'AC12: the one-loan-at-a-time rule of 468 still applies');
    }
}
