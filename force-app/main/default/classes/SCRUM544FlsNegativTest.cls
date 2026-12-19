/**
 * [SCRUM-544] AK8-Negativtest — eigenständiger Lauf gegen einen ECHTEN
 * Org-User ohne die SCRUM544-Berechtigung (Architect-Review 2026-12-19:
 * „deine Regel verlangt den eigenständigen Lauf gegen einen echten User").
 *
 * Nutzer: scr527.mgrb@resourceful-bear-6f1u4j.com — aktive Fixture aus
 * SCRUM-527, Profil „Standard Platform User". Per PermissionSetAssignment-
 * Gegenprobe in diesem Test verifiziert: trägt KEIN der field-gewährenden
 * PS (SCRUM544*, SCRUM531*, Agent_Field_Access, AncCrmIntegrationUser —
 * die Gewährungs-Liste stammt aus der FieldPermissions-Messung,
 * docs/SCRUM-544-notizen.md). Therefore SeeAllData=true (nur diese Methode
 * braucht Org-Daten; die Regression AK1–AK6 liegt ohne SeeAllData in
 * SCRUM544LoeschanfrageRegressionTest).
 *
 * Falsifizierbar in beide Richtungen:
 *  - Hätte ein Profil die neuenfelder automatisch gewährt, schlägt dieser
 *    Test FEHL und der Befund geht an PO/User (Eskalationspfad ADR-6).
 *  - Trüge der Ziel-User ein field-gewährendes PS, schlägt die
 *    Precondition fehl — der Test würde nicht für den falschen Grund
 *    bestehen.
 *
 * Assert-Schicht: Describe-Flags (isAccessible/isUpdateable) fuer alle 8
 * Anfrage-Felder + das Consent-Feld. Das ist die Schicht, die UI und
 * Plattform zuverlässig durchsetzen; SELECT-basierte FLS-Pruefung ist in
 * dieser Org unzuverlässig (Haus-Design T1 aus SCRUM531MarketingConsentFlsTest;
 * gemessener Test-Kontext-SOQL-Befund: docs/SCRUM-544-notizen.md + Jira).
 *
 * @author tester-agent
 * @date 2026-12-19
 */
@isTest(SeeAllData = true)
private class SCRUM544FlsNegativTest {

    @isTest
    static void ac8_echterUserOhnePS_kannAnfragedatenWederSehenNochBearbeiten() {
        // --- Precondition 1: echter User, aktives Profil, KEIN field-gewährendes PS ---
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
                   OR PermissionSet.Name LIKE 'SCRUM531%'
                   OR PermissionSet.Name LIKE 'Agent_Field%'
                   OR PermissionSet.Name = 'AncCrmIntegrationUser')];
        System.assertEquals(0, ps.size(),
            'Precondition: Ziel-User darf KEIN field-gewährendes PS tragen '
            + '(SCRUM544/531/Agent_Field_Access/AncCrm) — sonst läuft der '
            + 'Negativtest für den falschen Grund');

        // --- Precondition 2: Kontakt mit Anfragedaten (Admin-Kontext).
        // Owner = Negativ-User: Sharing ist damit keine Stoergröße (OWD
        // Contact ist privat — gemessen: Fremd-User bekam 0 Zeilen, waehrend
        // die Feld-Describe-Flags bereits false waren).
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

            // (1) Describe-Schicht: alle 8 Anfrage-Felder unsichtbar +
            // nicht schreibbar
            for (Schema.SObjectField feld : new List<Schema.SObjectField>{
                    Contact.Loeschanfrage_Datum__c,
                    Contact.Loeschanfrage_Faellig_am__c,
                    Contact.Loeschanfrage_Status__c,
                    Contact.Loeschanfrage_Rueckzug_Datum__c,
                    Contact.Loeschanfrage_Rueckzug_Benutzer__c,
                    Contact.Loeschung_Ausgefuehrt_Am__c,
                    Contact.Loeschanfrage_Prozess__c,
                    Contact.Loeschanfrage_Benachrichtigung_Zuletzt__c }) {
                Schema.DescribeFieldResult d = feld.getDescribe();
                System.assertEquals(false, d.isAccessible(),
                    'AK8: ' + d.getName() + ' ohne PS unsichtbar');
                System.assertEquals(false, d.isUpdateable(),
                    'AK8: ' + d.getName() + ' ohne PS nicht schreibbar');
            }

            // (2) Auch das SCRUM-531-Consent-Feld (fremde PS-Familie) ist
            // ohne Zuweisung unsichtbar
            System.assertEquals(false,
                Contact.MarketingConsentStatus__c.getDescribe().isAccessible(),
                'AK8: Consent-Feld ohne PS unsichtbar');
        }
        Test.stopTest();

        // Daten sind unangetastet (Negativ-Test hat nichts geschrieben)
        Contact nachher = [SELECT Loeschanfrage_Datum__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals(gespeichertesDatum, nachher.Loeschanfrage_Datum__c,
            'AK8: Negativ-Versuch hat keine Daten verändert');
    }
}