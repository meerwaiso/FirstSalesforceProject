/**
 * SCRUM-488: AbsenceSyncHandler.syncFor threw
 * 'System.QueryException: Variable does not exist: tmpVar1' for an Absence__c
 * INSERT made by a test class, while the same insert from anonymous Apex did
 * not throw. The throw was the compiler's rewrite of 'IN :Set' into tmpVarN.
 *
 * This class is the repro, and it is only meaningful in a test class: from
 * anonymous Apex the same insert never reaches the failing statement. Both
 * assertions are falsifiable: the inserts commit, so no query in syncFor raised
 * mid-save (a raise is CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY instead).
 *
 * Second method (the discriminator): the SAME two inserts inside
 * System.runAs. The SCRUM-487 fixtures wrap their Absence insert in runAs and
 * still threw tmpVar1 after the List conversion, so 'IN :Set' alone was NOT the
 * whole cause — the user-context switch is the other half, and this method is
 * written so a result in either direction decides it.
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

    @isTest
    static void insert_absence_under_run_as() {
        // Same sequence, one wrapper: the SCRUM-487 fixtures' Absence inserts all
        // live inside System.runAs, and those fixtures still threw tmpVar1 at
        // syncFor's first query AFTER the binds became Lists. If this method
        // throws, the user-context switch is the cause, not the bound Set.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            List<User> users = [SELECT Id FROM User WHERE IsActive = true LIMIT 2];
            System.assertEquals(2, users.size(), 'fixture: Test-Org has active Users');
            Id first = users[0].Id;
            Id second = users[1].Id;

            Absence__c seed = new Absence__c(
                Absent_User__c = first,
                Deputy__c = second,
                Start__c = Date.today().addDays(-3),
                End__c = Date.today().addDays(9)
            );
            insert seed;

            Absence__c row = new Absence__c(
                Absent_User__c = second,
                Deputy__c = first,
                Start__c = Date.today().addDays(-1),
                End__c = Date.today().addDays(5)
            );
            insert row;

            List<Id> ids = new List<Id>{ seed.Id, row.Id };
            List<Absence__c> both = [SELECT Id, Absent_User__c FROM Absence__c
                                     WHERE Id IN :ids];
            System.assertEquals(2, both.size(),
                                'SCRUM-488: the runAs wrapper is not the cause');

            delete row;
            delete seed;
        }
    }

    @isTest
    static void nested_run_as_after_setup_dml() {
        // The SCRUM-487 shape: Users the test creates, an Absence insert under
        // System.runAs(createdUser) that sits inside a config phase, and an
        // inner runAs of the running user. If the throw is about the context
        // rather than the query, this method reproduces it standalone - which
        // also makes it a second, independent route to the failure.
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User first = mkProbeUser(p.Id, 'A' + stamp);
        User second = mkProbeUser(p.Id, 'B' + stamp);

        // A PSA may not be inserted inside a runAs (measured: probe 3 threw
        // 'DML operation INSERT not allowed on PermissionSetAssignment' at the
        // call inside the block, probe 5 passed with the same call outside it).
        giveAbsenceGrants(first.Id);
        giveAbsenceGrants(second.Id);

        System.runAs(first) {
            System.runAs(new User(Id = UserInfo.getUserId())) {
                Absence__c seed = new Absence__c(
                    Absent_User__c = first.Id,
                    Deputy__c = second.Id,
                    Start__c = Date.today().addDays(-3),
                    End__c = Date.today().addDays(9)
                );
                insert seed;

                Absence__c row = new Absence__c(
                    Absent_User__c = second.Id,
                    Deputy__c = first.Id,
                    Start__c = Date.today().addDays(-1),
                    End__c = Date.today().addDays(5)
                );
                insert row;

                List<Id> ids = new List<Id>{ seed.Id, row.Id };
                List<Absence__c> both = [SELECT Id, Absent_User__c FROM Absence__c
                                         WHERE Id IN :ids];
                System.assertEquals(2, both.size(),
                                    'SCRUM-488: the nested context still saves');

                delete row;
                delete seed;
            }
        }

        // Users cannot be deleted (measured: 'DML operation Delete not allowed
        // on User'), so the probe rows stay, tagged 'SCRUM-488 probe' like the
        // house's SCRUM-487 fixtures leave their test Users.
    }

    @isTest
    static void run_as_created_user_only() {
        // Probe 4: only the outer wrapper — a User the test created, no inner
        // runAs of the running user.
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User first = mkProbeUser(p.Id, 'C' + stamp);
        User second = mkProbeUser(p.Id, 'D' + stamp);

        giveAbsenceGrants(first.Id);
        giveAbsenceGrants(second.Id);

        System.runAs(first) {
            Absence__c seed = new Absence__c(
                Absent_User__c = first.Id,
                Deputy__c = second.Id,
                Start__c = Date.today().addDays(-3),
                End__c = Date.today().addDays(9)
            );
            insert seed;

            Absence__c row = new Absence__c(
                Absent_User__c = second.Id,
                Deputy__c = first.Id,
                Start__c = Date.today().addDays(-1),
                End__c = Date.today().addDays(5)
            );
            insert row;

            List<Id> ids = new List<Id>{ seed.Id, row.Id };
            List<Absence__c> both = [SELECT Id, Absent_User__c FROM Absence__c
                                     WHERE Id IN :ids];
            System.assertEquals(2, both.size(),
                                'SCRUM-488: outer wrapper alone still saves');

            delete row;
            delete seed;
        }
    }

    @isTest
    static void run_as_running_user_with_created_records() {
        // Probe 5: only the inner wrapper, but the records it touches belong to
        // Users the test created — the shape probe 2 lacked.
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User first = mkProbeUser(p.Id, 'E' + stamp);
        User second = mkProbeUser(p.Id, 'F' + stamp);

        System.runAs(new User(Id = UserInfo.getUserId())) {
            Absence__c seed = new Absence__c(
                Absent_User__c = first.Id,
                Deputy__c = second.Id,
                Start__c = Date.today().addDays(-3),
                End__c = Date.today().addDays(9)
            );
            insert seed;

            Absence__c row = new Absence__c(
                Absent_User__c = second.Id,
                Deputy__c = first.Id,
                Start__c = Date.today().addDays(-1),
                End__c = Date.today().addDays(5)
            );
            insert row;

            List<Id> ids = new List<Id>{ seed.Id, row.Id };
            List<Absence__c> both = [SELECT Id, Absent_User__c FROM Absence__c
                                     WHERE Id IN :ids];
            System.assertEquals(2, both.size(),
                                'SCRUM-488: inner wrapper with created Users still saves');

            delete row;
            delete seed;
        }
    }

    @isTest
    static void other_dml_before_the_absence() {
        // Probe 6: the SCRUM-487 fixtures do other DML first — an insert of a
        // different object — and only then insert the Absence whose
        // save runs syncFor. If the earlier DML of ANOTHER object is what makes
        // the handler's bind blow up, this method throws tmpVar1.
        // Standard object only: the Prod-Org Drift Gate reddens on a component
        // naming a custom object no released artefact carries (measured on CI head
        // cba9a39, job 'Prod-Org Drift Gate': 2 components do not resolve in
        // Prod-Org, both from this class naming SalesPublicHoliday__c).
        Account acct = new Account(Name = 'SCRUM-488 probe account');
        insert acct;

        List<User> users = [SELECT Id FROM User WHERE IsActive = true LIMIT 2];
        System.assertEquals(2, users.size(), 'fixture: Test-Org has active Users');
        Id first = users[0].Id;
        Id second = users[1].Id;

        Absence__c seed = new Absence__c(
            Absent_User__c = first,
            Deputy__c = second,
            Start__c = Date.today().addDays(-3),
            End__c = Date.today().addDays(9)
        );
        insert seed;

        Absence__c row = new Absence__c(
            Absent_User__c = second,
            Deputy__c = first,
            Start__c = Date.today().addDays(-1),
            End__c = Date.today().addDays(5)
        );
        insert row;

        List<Id> ids = new List<Id>{ seed.Id, row.Id };
        List<Absence__c> both = [SELECT Id, Absent_User__c FROM Absence__c
                                 WHERE Id IN :ids];
        System.assertEquals(2, both.size(),
                            'SCRUM-488: earlier foreign DML is not the cause');

        delete row;
        delete seed;
        delete acct;
    }

    @isTest
    static void foreign_dml_inside_the_same_run_as() {
        // Probe 7, the last structural difference left: the SCRUM-487 config
        // phase does DML on OTHER objects inside the same System.runAs block that
        // then inserts the Absence. Probe 6 had the foreign insert outside any
        // runAs; probe 4 had the Absence alone inside one.
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User first = mkProbeUser(p.Id, 'G' + stamp);
        User second = mkProbeUser(p.Id, 'H' + stamp);
        giveAbsenceGrants(first.Id);
        giveAbsenceGrants(second.Id);

        System.runAs(first) {
            Account acct = new Account(Name = 'SCRUM-488 probe account');
            insert acct;

            Absence__c seed = new Absence__c(
                Absent_User__c = first.Id,
                Deputy__c = second.Id,
                Start__c = Date.today().addDays(-3),
                End__c = Date.today().addDays(9)
            );
            insert seed;

            Absence__c row = new Absence__c(
                Absent_User__c = second.Id,
                Deputy__c = first.Id,
                Start__c = Date.today().addDays(-1),
                End__c = Date.today().addDays(5)
            );
            insert row;

            List<Id> ids = new List<Id>{ seed.Id, row.Id };
            List<Absence__c> both = [SELECT Id, Absent_User__c FROM Absence__c
                                     WHERE Id IN :ids];
            System.assertEquals(2, both.size(),
                                'SCRUM-488: foreign DML inside the block still saves');

            delete row;
            delete seed;
            delete acct;
        }
    }

    @isTest
    static void nested_helper_frames() {
        // Probe 8, the last structural difference: in SCRUM-487 the inserts live
        // two helper frames deep (acNN -> setupConfig -> mkAbsence), and the runAs
        // block is opened in the innermost helper, not in the test method. If the
        // frame depth is what breaks the handler's bind slot, this throws tmpVar1.
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User first = mkProbeUser(p.Id, 'I' + stamp);
        User second = mkProbeUser(p.Id, 'J' + stamp);
        giveAbsenceGrants(first.Id);
        giveAbsenceGrants(second.Id);

        seedAbsenceFrame(first.Id, second.Id);

        List<Id> ids = new List<Id>{ firstProbeIds[0], firstProbeIds[1] };
        List<Absence__c> both = [SELECT Id FROM Absence__c WHERE Id IN :ids];
        System.assertEquals(2, both.size(), 'probe 8: both rows are in the org');
        // The delete has to sit in a user mode: the method already wrote Users
        // (setup objects), so a System-context delete raises MIXED_DML_OPERATION
        // (measured on CI head cba9a39, job 'Metadata, Apex & Session Smoke').
        System.runAs(new User(Id = UserInfo.getUserId())) {
            delete both;
        }
    }

    // Probe 9/10 (29.11, after SCRUM-487 gate 8): the split fixtures still throw
    // at syncFor line 77 with the Absence save in a method of its own, while the
    // trigger-driven saves above save. The handler is therefore asked DIRECTLY,
    // with no DML in the transaction at all — user mode (probe 9) and System
    // context (probe 10). Whichever throws names the context as the cause.
    @isTest
    static void direct_sync_for_in_user_mode() {
        List<User> users = [SELECT Id FROM User WHERE IsActive = true LIMIT 2];
        System.assertEquals(2, users.size(), 'fixture: two active Users');
        System.runAs(new User(Id = UserInfo.getUserId())) {
            AbsenceSyncHandler.syncFor(new Set<Id>{ users[0].Id });
        }
    }

    @isTest
    static void direct_sync_for_in_system_context() {
        List<User> users = [SELECT Id FROM User WHERE IsActive = true LIMIT 2];
        System.assertEquals(2, users.size(), 'fixture: two active Users');
        AbsenceSyncHandler.syncFor(new Set<Id>{ users[0].Id });
    }

    private static Id[] firstProbeIds = new Id[2];

    private static void seedAbsenceFrame(Id firstId, Id secondId) {
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Absence__c seed = new Absence__c(
                Absent_User__c = firstId,
                Deputy__c = secondId,
                Start__c = Date.today().addDays(-3),
                End__c = Date.today().addDays(9)
            );
            insert seed;

            Absence__c row = new Absence__c(
                Absent_User__c = secondId,
                Deputy__c = firstId,
                Start__c = Date.today().addDays(-1),
                End__c = Date.today().addDays(5)
            );
            insert row;

            firstProbeIds[0] = seed.Id;
            firstProbeIds[1] = row.Id;
        }
    }

    private static Id lookupPs(String psName) {
        List<PermissionSet> found =
            [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        System.assert(
            !found.isEmpty(), 'precondition: Permission Set ' + psName + ' is live'
        );
        return found[0].Id;
    }

    private static void giveAbsenceGrants(Id userId) {
        // The created Users need what a standing user has on Absence__c, or the
        // probe fails with 'Access to entity Absence__c denied' instead of
        // testing the bind (measured in probe 3 and 4).
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = lookupPs('SCRUM457_AbsenceRead')
        );
        insert new PermissionSetAssignment(
            AssigneeId = userId,
            PermissionSetId = lookupPs('SCRUM457_AbsenceWrite')
        );
    }

    private static User mkProbeUser(Id profileId, String name) {
        User u = new User(
            ProfileId = profileId,
            LastName = 'SCRUM-488 probe ' + name,
            Alias = ('s488' + name).left(8),
            Email = 'scr488probe' + name + '@example.invalid',
            Username = 'scr488probe' + name + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }
}
