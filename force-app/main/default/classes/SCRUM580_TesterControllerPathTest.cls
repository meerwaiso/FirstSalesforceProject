/**
 * [SCRUM-580] Tester-Ergaenzung: Controller-3-Pfad-Gate, SELBSTENTSCHLT
 * (eigene Test-Daten, kein @SeeAllData -- test-hygiene-gate verbietet
 * beides; gemessen: runAs ist in Anonymous nicht zulaessig, TypeException).
 *
 * Muster 1:1 nach der bewiesenen Dev-Form (SCRUM580_QualificationOverview-
 * Test.testFls_overviewAccess): mkUser/grantPs + Gesamtwrapping in
 * runAs(owner), Business-DML darin, startTest/stopTest.
 *
 * Pfade:
 * (a) Owner: Account-Owner -> status OK, Zeilen vorhanden.
 * (b) FLS: 575-Viewer-PS -> status OK (Pfad-Beweis; Teil-FLS-Spalten-
 *     Gates = Dev-Evidenz testFls_overviewAccess).
 * (c) Verweigerung: User ohne Qualification-FLS -> NO_ACCESS, 0 Zeilen.
 *
 * Live-Owner-Pfad gegen Org-Fixtur: tests/e2e/scr580-e2e-remind-run.apex
 * (CLI = A-Owner, Headcount/Gap/Scoping gemessen).
 *
 * @author tester-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM580_TesterControllerPathTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'C580T' + tag,
            Alias = ('c580' + tag).length() > 8 ? ('c580' + tag).substring(0, 8) : ('c580' + tag),
            Email = 'c580' + tag + stamp + '@example.invalid',
            Username = 'c580' + tag + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin'
        );
        insert u;
        return u;
    }

    private static void grantPs(User u, String psName) {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
    }

    @isTest
    static void testDreiPfade_gaten() {
        User owner = mkUser('o1');
        grantPs(owner, 'SCRUM574_Training_Management');
        User viewer = mkUser('v1');
        grantPs(viewer, 'SCRUM575_Booking_Viewer');
        User fremd = mkUser('x1');

        // Haus-Pattern (gemessen an modelle/mkKurs): ALLE Non-Setup-DML
        // inside runAs -- sonst MIXED_DML_OPERATION (PSA vor Product2).
        System.runAs(owner) {
            Product2 modell = new Product2(Name = 'C580 Modell ' + DateTime.now().getTime());
            insert modell;
            Account konto = new Account(Name = 'C580 Pfad AG');
            Contact person = new Contact(LastName = 'C580 Pfad');
            insert konto;
            person.AccountId = konto.Id;
            insert person;
            insert new Qualification__c(
                Contact__c = person.Id,
                Device_Model__c = modell.Id,
                Valid_From__c = Date.today(),
                Valid_Until__c = Date.today().addDays(30),
                Employer_Account__c = konto.Id
            );
            Test.startTest();
            // (a) Owner-Pfad: volle Anzeige
            QualificationOverviewController.Overview ovOwner =
                QualificationOverviewController.getOverview(konto.Id);
            System.assertEquals('OK', ovOwner.status, 'Owner-Pfad: status OK');
            System.assert(ovOwner.models.size() > 0, 'Owner-Pfad: Modellzeilen vorhanden');
            System.assert(ovOwner.persons.size() > 0, 'Owner-Pfad: Personenzeilen vorhanden');

            // (b) FLS-Pfad: 575-Viewer sieht die Uebersicht
            System.runAs(viewer) {
                QualificationOverviewController.Overview ovViewer =
                    QualificationOverviewController.getOverview(konto.Id);
                System.assertEquals('OK', ovViewer.status,
                    'FLS-Pfad: 575-Viewer sieht die Uebersicht');
            }

            // (c) Verweigerung: fremd ohne Qualification-FLS
            System.runAs(fremd) {
                QualificationOverviewController.Overview ovFremd =
                    QualificationOverviewController.getOverview(konto.Id);
                System.assertEquals('NO_ACCESS', ovFremd.status,
                    'Verweigerung: fremder User ohne Qualification-FLS');
                System.assertEquals(0, ovFremd.persons.size(), 'Verweigerung: keine Personen');
                System.assertEquals(0, ovFremd.models.size(), 'Verweigerung: keine Modelle');
            }
            Test.stopTest();
        }
    }
}