/**
 * [SCRUM-580] Tester-Ergaenzung: Controller-3-Pfad-Gate live in der Org.
 * runAs ist nur im Test-Kontext moeglich (gemessen: TypeException in
 * Anonymous) -- deshalb als Testklasse, Lauf gegen Test-Org.
 *
 * Pfade (QualificationOverviewController.getOverview):
 * - Owner-Pfad: CLI-User ist Account-A-Owner (Befund 25271) -> volle
 *   Anzeige, Test laeuft im Admin-Kontext (Running-User = Owner).
 * - FLS-Pfad: Meerwais (Admin) ist NICHT A-Owner, Qualification
 *   accessible -> Daten kommen (status != NO_ACCESS).
 * - Verweigerung: scr527.mgrb (Platform-User, kein Qualification-PS)
 *   -> NO_ACCESS oder Exception (Platform-User could reject the
 *   Account USER_MODE query) -- beides = keine Datenpreisgabe.
 * Teil-FLS-Spalten-Gates (575-Viewer sieht nur erlaubte Spalten):
 * Dev-Evidenz testFls_overviewAccess -- hier nicht dupliziert.
 *
 * Nur Leseoperationen im Test + Fixture-Referenzen ueber Namen.
 *
 * @author tester-agent
 * @date 2027-01-01
 */
@isTest
private class SCRUM580_TesterControllerPathTest {

    private static Account accA() {
        return [SELECT Id, OwnerId FROM Account
                WHERE Name = 'TEST-SCRUM578 Firma A' LIMIT 1];
    }

    private static User meerwais() {
        return [SELECT Id FROM User WHERE Id = '005WU000017tBhRYAU'];
    }

    private static User platformNeg() {
        return [SELECT Id FROM User
                WHERE Username = 'scr527.mgrb@resourceful-bear-6f1u4j.com'];
    }

    // Owner-Pfad: Running-User (Admin/CLI) ist A-Owner -> volle Anzeige
    @isTest
    static void testOwnerPath_volleAnzeige() {
        Account a = accA();
        System.assertEquals(UserInfo.getUserId(), a.OwnerId,
            'Fixtur-Voraussetzung: CLI-User ist Account-A-Owner (Befund 25271)');
        QualificationOverviewController.Overview ov =
            QualificationOverviewController.getOverview(a.Id);
        System.assertNotEquals('NO_ACCESS', ov.status,
            'Owner-Pfad darf nicht verweigern');
        System.assert(ov.models.size() > 0,
            'Owner-Pfad liefert Modellzeilen (Fixtur R1/R3/R4 + 578-Bestand)');
    }

    // FLS-Pfad: Meerwais (Admin, nicht Owner) -> Qualification accessible
    @isTest
    static void testFlsPath_datenKommen() {
        Account a = accA();
        User mw = meerwais();
        System.runAs(mw) {
            QualificationOverviewController.Overview ov =
                QualificationOverviewController.getOverview(a.Id);
            System.assertNotEquals('NO_ACCESS', ov.status,
                'FLS-Pfad (Admin, nicht Owner) darf nicht verweigern');
        }
    }

    // Verweigerung: Platform-User ohne Qualification-Zugriff
    @isTest
    static void testDenyPath_keinePreisgabe() {
        Account a = accA();
        User neg = platformNeg();
        Boolean denied = false;
        String outcome = '-';
        System.runAs(neg) {
            try {
                QualificationOverviewController.Overview ov =
                    QualificationOverviewController.getOverview(a.Id);
                denied = (ov.status == 'NO_ACCESS');
                outcome = 'status=' + ov.status;
            } catch (Exception e) {
                // Platform-User kann die Account-USER_MODE-Query ablehnen --
                // auch das ist keine Datenpreisgabe
                denied = true;
                outcome = 'EXCEPTION';
            }
        }
        System.assert(denied,
            'Verweigerung-Pfad muss entweder NO_ACCESS liefern oder exzeptionieren, Outcome: ' + outcome);
    }
}