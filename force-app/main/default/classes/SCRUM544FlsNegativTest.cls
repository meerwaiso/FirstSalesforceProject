/**
 * [SCRUM-544] AK8-Negativtest — eigenständiger Lauf gegen einen ECHTEN
 * Org-User ohne die SCRUM544-Berechtigung (Architect-Review 2026-12-19:
 * „deine Regel verlangt den eigenständigen Lauf gegen einen echten User").
 *
 * Nutzer: scr527.mgrb@resourceful-bear-6f1u4j.com — aktive Fixture aus
 * SCRUM-527, Profil „Standard Platform User", per PermissionSetAssignment-
 * Gegenprobe in diesem Test verifiziert: KEIN SCRUM544-/SCRUM531-PS.
 * Therefore SeeAllData=true (nur diese Methode braucht Org-Daten; die
 * Regression AK1–AK6 liegt ohne SeeAllData in
 * SCRUM544LoeschanfrageRegressionTest).
 *
 * Falsifizierbar in beide Richtungen:
 *  - Hätte ein Profil die neuenfelder automatisch gewährt (Org-Bekanntheft
 *    unzuverlässiger Profile-Auto-Grant, Memory 421/430), schlägt dieser
 *    Test FEHL und der Befund geht an PO/User (Eskalationspfad ADR-6).
 *  - Wäre der Ziel-User nicht PS-frei, schlägt die Precondition fehl —
 *    der Test würde nicht für den falschen Grund bestehen.
 *
 * Belegt wird: (1) Schema-Describe isAccessible/isUpdateable == false auf
 * allen 8 Anfrage-Feldern, (2) Lesen per SOQL scheitert, (3) Schreiben per
 * DML scheitert. RunAs umgeht FLS nicht (Haus-Befund SCRUM531FlsTest).
 *
 * @author tester-agent
 * @date 2026-12-19
 */
@isTest(SeeAllData = true)
private class SCRUM544FlsNegativTest {

    private static final List<String> ANFRAGE_FELDER = new List<String>{
        'Loeschanfrage_Datum__c', 'Loeschanfrage_Faellig_am__c',
        'Loeschanfrage_Status__c', 'Loeschanfrage_Rueckzug_Datum__c',
        'Loeschanfrage_Rueckzug_Benutzer__c', 'Loeschung_Ausgefuehrt_Am__c',
        'Loeschanfrage_Prozess__c', 'Loeschanfrage_Benachrichtigung_Zuletzt__c'
    };

    @isTest
    static void ac8_echterUserOhnePS_kannAnfragedatenWederSehenNochBearbeiten() {
        // --- Precondition: echter User, aktives Profil, KEIN SCRUM544-PS ---
        User ziel = [SELECT Id, Username, Profile.Name, IsActive
                     FROM User
                     WHERE Username = 'scr527.mgrb@resourceful-bear-6f1u4j.com'
                     LIMIT 1];
        System.assertNotEquals(null, ziel,
            'Precondition: AK8-Ziel-User muss in der Org existieren');
        System.assertEquals(true, ziel.IsActive, 'Precondition: User aktiv');
        List<PermissionSetAssignment> ps = [
            SELECT PermissionSet.Name
            FROM PermissionSetAssignment
            WHERE AssigneeId = :ziel.Id
              AND (PermissionSet.Name LIKE 'SCRUM544%'
                   OR PermissionSet.Name LIKE 'SCRUM531%')];
        System.assertEquals(0, ps.size(),
            'Precondition: Ziel-User darf keine SCRUM544/531-PS tragen — sonst '
            + 'würde der Negativtest für den falschen Grund bestehen');

        // Fixture: Kontakt MIT Anfragedaten, angelegt im Admin-Kontext.
        // Owner = Negativ-User: damit scheidet Sharing als Stoergröße aus
        // (OWD Contact ist privat — gemessen erster Lauf: ein Fremd-User
        // bekam 0 Zeilen, waehrend die Feld-Describe-Flags bereits false
        // waren; der Negativ-Nachweis muss FLS, nicht Sharing beweisen).
        Contact c = new Contact(LastName = 'Ak8Negativ544', FirstName = 'Erika',
                                Email = 'ak8negativ544@example.invalid');
        c.Loeschanfrage_Datum__c = Date.today();
        insert c; // Trigger: Status Offen + Widerruf
        update new Contact(Id = c.Id, OwnerId = ziel.Id);
        Date gespeichertesDatum = [SELECT Loeschanfrage_Datum__c
                                   FROM Contact WHERE Id = :c.Id].Loeschanfrage_Datum__c;
        System.assertNotEquals(null, gespeichertesDatum,
            'Precondition: Anfrage ist auf dem Kontakt gespeichert');

        Test.startTest();
        System.runAs(ziel) {
            // (0) Vorbedingung: Contact-Objektzugriff besteht — sonst
            // bestünden die Feld-Asserts für den falschen Grund
            System.assertEquals(true, Contact.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard-Profil hat Contact-Objektzugriff');

            // (1) Schema-Ebene: alle 8 Anfrage-Felder unsichtbar + nicht schreibbar
            System.assertEquals(false,
                Contact.Loeschanfrage_Datum__c.getDescribe().isAccessible(),
                'AK8: Eingangsdatum ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Datum__c.getDescribe().isUpdateable(),
                'AK8: Eingangsdatum ohne PS nicht schreibbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Faellig_am__c.getDescribe().isAccessible(),
                'AK8: Fälligkeit ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Status__c.getDescribe().isAccessible(),
                'AK8: Status ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Rueckzug_Datum__c.getDescribe().isAccessible(),
                'AK8: Rückzugsdatum ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Rueckzug_Benutzer__c.getDescribe().isAccessible(),
                'AK8: Rückzug-Benutzer ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschung_Ausgefuehrt_Am__c.getDescribe().isAccessible(),
                'AK8: Ausführungsdatum ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Prozess__c.getDescribe().isAccessible(),
                'AK8: Prozess ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.Loeschanfrage_Benachrichtigung_Zuletzt__c.getDescribe().isAccessible(),
                'AK8: Benachrichtigungs-Marker ohne PS unsichtbar');
            System.assertEquals(false,
                Contact.MarketingConsentStatus__c.getDescribe().isAccessible(),
                'AK8: auch das SCRUM-531-Consent-Feld ohne PS unsichtbar');

            // (2) Lesen: der Wert darf nicht lesbar sein. Gemessen (erster
            // Lauf): die Org wirft auf SOQL/DML gegen FLS-gesperrte Felder
            // NICHT, sondern liefert 0 Zeilen bzw. verwirft den Wert stumm.
            // Der Nachweis ist deshalb: jeder erlaubte Pfad muss den WERT
            // unreadable lassen — wäre er lesbar, würde der Test rot.
            Exception leseFehler = null;
            List<Contact> gelesen = null;
            try {
                gelesen = [SELECT Loeschanfrage_Datum__c
                           FROM Contact WHERE Id = :c.Id];
            } catch (Exception e) {
                leseFehler = e;
            }
            if (leseFehler == null) {
                for(Contact zeile : gelesen) {
                    System.assertEquals(null, zeile.Loeschanfrage_Datum__c,
                        'AK8: Eingangsdatum-Wert darf ohne PS nicht lesbar sein');
                }
            }

            // (3) Schreiben: der gespeicherte Wert darf nicht veraenderbar sein
            Contact upd = new Contact(Id = c.Id);
            upd.Loeschanfrage_Datum__c = Date.today().addDays(-3);
            update upd;
            Contact nachher = [SELECT Loeschanfrage_Datum__c
                               FROM Contact WHERE Id = :c.Id];
            System.assertEquals(gespeichertesDatum, nachher.Loeschanfrage_Datum__c,
                'AK8: Eingangsdatum darf ohne PS nicht bearbeitet werden');
        }
        Test.stopTest();

        // Nachweis: die Daten sind unangetastet (der Versuch hat nichts geändert)
        Contact nachher = [SELECT Loeschanfrage_Datum__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals(gespeichertesDatum, nachher.Loeschanfrage_Datum__c,
            'AK8: Negativ-Versuch hat keine Daten verändert');
    }
}