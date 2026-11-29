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
public class SCRUM488AbsenceFixtureTest {
    @isTest
    private static void insert_absence_through_the_trigger() {
        // A manager who really owns Accounts, so Q5 has something to write.
        User manager = null;
        User deputy = null;
        for (User u : [
                SELECT Id, Name FROM User
                WHERE IsActive = true AND Name <> 'Unlimited-Complexity-User'
        ]) {
            Integer owned = 0;
            for (Account a : [SELECT Id FROM Account WHERE OwnerId = :u.Id]) {
                owned++;
                if (owned > 0) {
                    break;
                }
            }
            if (owned > 0 && manager == null) {
                manager = u;
                continue;
            }
            if (manager != null && deputy == null && u.Id != manager.Id) {
                deputy = u;
                break;
            }
        }
        System.assertNotEquals(null, manager, 'fixture: need a User who owns an Account');
        System.assertNotEquals(null, deputy, 'fixture: need a second User as the deputy');
        Id accountId = null;
        for (Account a : [SELECT Id FROM Account WHERE OwnerId = :manager.Id]) {
            accountId = a.Id;
            break;
        }

        // THE INSERT: the statement that made the handler throw.
        Absence__c row = new Absence__c(
            Absent_User__c = manager.Id,
            Deputy__c = deputy.Id,
            Start__c = Date.today().addDays(-1),
            End__c = Date.today().addDays(5)
        );
        insert row;

        // The handler ran to its last query: the manager's Account now carries
        // the window (Q5 wrote it; a throw in Q1 would have stopped earlier).
        Account a = [SELECT Id, Absence_Start__c, Absence_End__c, Absence_Deputy__c
                     FROM Account WHERE Id = :accountId];
        System.assertEquals(Date.today().addDays(-1),
                            a.Absence_Start__c,
                            'SCRUM-488: the handler reached Q5, the window is on the Account');
        System.assertEquals(manager.Id, a.OwnerId, 'fixture: same manager');

        Absence__c back = [SELECT Id, Absent_User__c FROM Absence__c
                           WHERE Absent_User__c = :manager.Id AND Id = :row.Id];
        System.assertEquals(1, back.size(), 'SCRUM-488: the row committed');

        // Clean up: the org keeps its Absence__c count.
        delete row;
    }
}
