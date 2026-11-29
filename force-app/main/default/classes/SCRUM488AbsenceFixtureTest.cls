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
        // The manager is whoever really owns an Account, so Q5 has a record to
        // write and the fixture invents no User. Read directly: picking the
        // owner by scanning Users with a per-user query returned nothing inside
        // a test class (measured: the loop ran, owned stayed 0), while the same
        // query from anonymous Apex found 13 Accounts for the same User.
        List<Account> anchors = [SELECT Id, OwnerId FROM Account LIMIT 1];
        System.assertEquals(1, anchors.size(), 'fixture: Test-Org holds Accounts');
        Account anchor = anchors[0];
        Id managerId = anchor.OwnerId;
        System.assertNotEquals(null, managerId, 'fixture: the Account has an owner');

        // A second User for the deputy — never the manager.
        List<User> others = [
            SELECT Id FROM User WHERE IsActive = true AND Id != :managerId LIMIT 1
        ];
        System.assertEquals(1, others.size(), 'fixture: a second active User exists');
        Id deputyId = others[0].Id;

        // THE INSERT: the statement that made the handler throw.
        Absence__c row = new Absence__c(
            Absent_User__c = managerId,
            Deputy__c = deputyId,
            Start__c = Date.today().addDays(-1),
            End__c = Date.today().addDays(5)
        );
        insert row;

        // The handler ran to its last query: the manager's Account now carries
        // the window (Q5 wrote it; a throw in Q1 would have stopped earlier).
        Account after = [SELECT Id, OwnerId, Absence_Start__c, Absence_End__c, Absence_Deputy__c
                         FROM Account WHERE Id = :anchor.Id];
        System.assertEquals(Date.today().addDays(-1),
                            after.Absence_Start__c,
                            'SCRUM-488: the handler reached Q5, the window is on the Account');
        System.assertEquals(managerId, after.OwnerId, 'fixture: same owner before and after');

        List<Absence__c> back = [SELECT Id, Absent_User__c FROM Absence__c
                                 WHERE Absent_User__c = :managerId AND Id = :row.Id];
        System.assertEquals(1, back.size(), 'SCRUM-488: the row committed');

        // Clean up: the org keeps its Absence__c count.
        delete row;
    }
}
