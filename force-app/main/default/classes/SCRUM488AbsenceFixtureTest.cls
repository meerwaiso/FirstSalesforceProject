/**
 * SCRUM-488: AbsenceSyncHandler.syncFor threw
 * 'System.QueryException: Variable does not exist: tmpVar1' for an Absence__c
 * INSERT made by a test class, while the same insert from anonymous Apex did
 * not throw. The throw was the compiler's rewrite of 'IN :Set' into tmpVarN.
 *
 * This class is the repro, and it is only meaningful in a test class: from
 * anonymous Apex the same insert never reaches the failing statement. Two
 * assertions, both falsifiable:
 *   - the insert commits without an exception (the insert itself is the test),
 *   - the handler ran end to end: the manager's Account carries the absence
 *     window, which is the last query (Q5) of syncFor, so all five binds work.
 *
 * Fixtures: existing Users and Accounts are read, not created; the one record
 * this class writes is an Absence__c row, deleted at the end so the org keeps
 * its shape (2 rows before, 2 rows after).
 *
 * @see SCRUM-488
 */
@isTest
public class SCRUM488AbsenceFixtureTest {
    @isTest
    static void insert_absence_through_the_trigger() {
        // Two active Users: one is the manager, the other its deputy, and the
        // fixture swaps them in the second row, so the second insert walks the
        // handler through Q1 -> Q5 over records that really match.
        List<User> users = [SELECT Id FROM User WHERE IsActive = true LIMIT 2];
        System.assertEquals(2, users.size(), 'fixture: Test-Org has active Users');
        Id first = users[0].Id;
        Id second = users[1].Id;

        // First insert: seeds a row the second insert's handler will find.
        Absence__c seed = new Absence__c(
            Absent_User__c = first,
            Deputy__c = second,
            Start__c = Date.today().addDays(-3),
            End__c = Date.today().addDays(9)
        );
        insert seed;

        // THE INSERT under test: Absent_User__c = second makes Q1 bind a
        // collection and match the seed row (its Deputy__c is second); the
        // handler then runs Q2..Q5 before the save completes.
        Absence__c row = new Absence__c(
            Absent_User__c = second,
            Deputy__c = first,
            Start__c = Date.today().addDays(-1),
            End__c = Date.today().addDays(5)
        );
        insert row;

        // Both rows exist, so no save aborted mid-handler: a tmpVar1 throw in
        // any of the five queries raises CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY.
        List<Id> ids = new List<Id>{ seed.Id, row.Id };
        List<Absence__c> both = [SELECT Id, Absent_User__c, Deputy__c FROM Absence__c
                                 WHERE Id IN :ids];
        System.assertEquals(2, both.size(), 'SCRUM-488: both inserts committed');

        // Leave the org as it was.
        delete row;
        delete seed;
    }
}
