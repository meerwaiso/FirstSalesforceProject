/**
 * [SCRUM-553] DemoReservationPickupTest — AC5 (pickup creates the loan) and
 * the ordering guarantee behind T8.
 *
 * T7  status flip Reserved -> Picked_Up creates the loan from the reservation
 *     data (device, customer, colleague, Start = pickup day, Due = reservation
 *     end), sets Reservation_Loan__c, and the EXISTING LoanRecordGuard writes
 *     the device to Lent_Out with its current-customer half (AC12: unchanged).
 * T8  the loan born from the pickup is NOT blocked by the AC6 overlap query:
 *     the status flip already ran in the user's DML, so the record reads
 *     Picked_Up when LoanRecordGuard looks for Reserved clashes.
 * Terminal: Picked_Up cannot be changed again.
 *
 * @author developer-agent
 * @date 2026-12-23
 */
@isTest
private class DemoReservationPickupTest {

    private static final Date TODAY = Date.today();

    @TestSetup
    static void setup_fixtures() {
        insert new Account(Name = '553 Pickup Customer');
        insert new Demo_Devic__c(Designation_Name__c = '553 Pickup Scanner', Serial_Number__c = 'SN-553-P01');
        Demo_Reservation__c res = new Demo_Reservation__c(
            Reservation_Device__c = [SELECT Id FROM Demo_Devic__c WHERE Serial_Number__c = 'SN-553-P01'].Id,
            Reservation_Customer__c = [SELECT Id FROM Account WHERE Name = '553 Pickup Customer'].Id,
            Reservation_Start_Date__c = TODAY + 5,
            Reservation_End_Date__c = TODAY + 10);
        insert res;
    }

    private static Demo_Reservation__c theReservation() {
        return [SELECT Id, Reservation_Device__c, Reservation_Customer__c, Reservation_Colleague__c,
                       Reservation_End_Date__c, Reservation_Status__c
                FROM Demo_Reservation__c LIMIT 1];
    }

    @isTest
    static void ac5_pickup_createsTheLoanFromTheReservation() {
        Demo_Reservation__c res = theReservation();
        // Pickup: the reserving colleague (the saving user here) flips the status.
        update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Picked_Up');

        List<Loan_Record__c> loans = [SELECT Id, Loan_Devic__c, Loan_Customer__c, Loan_Colleague__c,
                                             Loan_Start_Datum__c, Loan_Due_Datum__c, Loan_Return_Datum__c,
                                             Loan_History_Facts__c
                                      FROM Loan_Record__c];
        System.assertEquals(1, loans.size(), 'AC5/T7: exactly one loan was created by the pickup');
        Loan_Record__c loan = loans[0];
        System.assertEquals(res.Reservation_Device__c, loan.Loan_Devic__c, 'AC5: the loan names the reserved device');
        System.assertEquals(res.Reservation_Customer__c, loan.Loan_Customer__c, 'AC5: the loan names the customer');
        System.assertEquals(res.Reservation_Colleague__c, loan.Loan_Colleague__c, 'AC5: the loan names the reserving colleague');
        System.assertEquals(Date.today(), loan.Loan_Start_Datum__c, 'AC5: the loan starts with the pickup, not the reservation start');
        System.assertEquals(res.Reservation_End_Date__c, loan.Loan_Due_Datum__c, 'AC5: the loan is due with the reservation end');
        System.assertEquals(null, loan.Loan_Return_Datum__c, 'AC5: the new loan is open');

        Demo_Reservation__c linked = [SELECT Reservation_Loan__c, Reservation_Status__c FROM Demo_Reservation__c WHERE Id = :res.Id];
        System.assertEquals(loan.Id, linked.Reservation_Loan__c, 'AC5: the reservation points at its loan');
        System.assertEquals('Picked_Up', linked.Reservation_Status__c, 'AC5: the reservation reads Picked_Up');

        // The device half is written by the EXISTING LoanRecordGuard (AC12).
        Demo_Devic__c device = [SELECT Status__c, Current_Customer__c, Current_Loan_Colleague__c, Current_Loan_Due_Date__c
                                FROM Demo_Devic__c WHERE Id = :res.Reservation_Device__c];
        System.assertEquals('Lent_Out', device.Status__c, 'T7: the device reads lent out');
        System.assertEquals(res.Reservation_Customer__c, device.Current_Customer__c, 'T7: the device names the customer');
        System.assertEquals(res.Reservation_Colleague__c, device.Current_Loan_Colleague__c, 'T7: the device names the colleague');
        System.assertEquals(res.Reservation_End_Date__c, device.Current_Loan_Due_Date__c, 'T7: the device carries the due date');
    }

    @isTest
    static void ac5_pickedUpIsTerminal() {
        Demo_Reservation__c res = theReservation();
        update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Picked_Up');
        Boolean refused = false;
        try {
            update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Cancelled');
        } catch (Exception e) {
            refused = true;
            System.debug('553 pickup reopen refused: ' + e.getMessage());
        }
        System.assert(refused, 'AC5: Picked_Up is terminal');
        System.assertEquals(1, [SELECT Id FROM Loan_Record__c].size(), 'AC5n: the terminal state created no second loan');
    }

    @isTest
    static void ac5_pickupByStranger_refused() {
        Demo_Reservation__c res = theReservation();
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User stranger = new User(
            ProfileId = p.Id, LastName = 'PickupStranger', Alias = 'p553str',
            Email = 's553p' + stamp + '@example.invalid',
            Username = 's553p' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', UserPermissionsMarketingUser = true);
        insert stranger; // Setup-DML first (MIXED_DML)

        Boolean refused = false;
        System.runAs(stranger) {
            try {
                update new Demo_Reservation__c(Id = res.Id, Reservation_Status__c = 'Picked_Up');
            } catch (Exception e) {
                refused = true;
                System.debug('553 stranger pickup refused: ' + e.getMessage());
            }
        }
        System.assert(refused, 'AC4/AC5: only the reserving colleague or a team lead may pick up');
        System.assertEquals(0, [SELECT Id FROM Loan_Record__c].size(), 'AC5n: the refused pickup created no loan');
    }
}
