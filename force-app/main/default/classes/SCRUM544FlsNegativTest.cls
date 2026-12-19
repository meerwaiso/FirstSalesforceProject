/**
 * [SCRUM-544] AK8-Negativtest + DoD-Positivpaar — FLS-Beweis gegen echten
 * FLS-Zwang (System.runAs), Haus-Modell SCRUM449OpportunityRiskFlsTest.
 *
 * AK8: «Nutzer ohne die passende Berechtigung können Anfragedaten weder sehen
 * noch bearbeiten.» Der Beweis läuft gegen ECHTE Plattform-FLS: ein im Test
 * angelegter Standard-User OHNE Permission Set wird per System.runAs zum
 * laufenden User — runAs berechnet die Describe-Flags aus den realen Rechten
 * dieses Users (Profil + PS-Zuweisungen), nicht aus Metadaten-Dateien. Das ist
 * die von scripts/test-hygiene-gate.py verordnete Form («create the users and
 * records the test needs inside the test»). Kein SeeAllData, kein fester User
 * in SOQL — beides macht den Test org-abhaengig und laesst das Prod-Org-Drift-
 * Gate rot (SCRUM-477/478). Ob ECHTE Benutzer in einer Org das PS tragen, ist
 * ein Release-Readback (scripts/fls-check.sh + PSA-Query), kein Test.
 *
 * Describe-Schicht (isAccessible/isUpdateable) ist die Ebene, die UI und
 * Plattform durchsetzen. SELECT-basierte FLS-Pruefung ist im Test-Kontext
 * dieser Org unzuverlässig (gemessener Wert trotz Describe=false, Haus-Design
 * T1 aus SCRUM531MarketingConsentFlsTest; Befund in docs/SCRUM-544-notizen.md
 * + Jira). Deshalb wird hier nur die Describe-Schicht assertiert.
 *
 * Falsifizierbar in beide Richtungen:
 *  - Gewaehrte ein Profil die neuenfelder automatisch, schlage ich FEHL im
 *    Negativ-Teil (Befund an PO/User, Eskalationspfad ADR-6).
 *  - Trate dem Ziel-User das PS nicht zu, schlage ich FEHL im Positiv-Teil —
 *    der Test bestünde nicht für den falschen Grund.
 *
 * MIXED-DML-Hauslehre (SCRUM-442/449): Der PSA-Insert ist Setup-DML im
 * System-Kontext; ein User kann sich kein PSA selbst erteilen — er bleibt
 * ausserhalb des runAs-Blocks. Die Testmethode enthaelt ausser User- und PSA-
 * Insert (beide Setup) keine Nicht-Setup-DML, daher kein Mixed-DML.
 *
 * @author tester-agent
 * @date 2026-12-19
 */
@isTest
private class SCRUM544FlsNegativTest {

    private static User mkUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        return new User(
            ProfileId = p.Id,
            LastName = 'Ak8544',
            Alias = alias, // max 8 chars (org limit)
            Email = alias + '544@example.invalid',
            Username = alias + '544_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (verified)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles' // UTC rejected here (verified)
        );
    }

    private static List<Schema.SObjectField> requestFields() {
        return new List<Schema.SObjectField>{
            Contact.Loeschanfrage_Datum__c,
            Contact.Loeschanfrage_Faellig_am__c,
            Contact.Loeschanfrage_Status__c,
            Contact.Loeschanfrage_Rueckzug_Datum__c,
            Contact.Loeschanfrage_Rueckzug_Benutzer__c,
            Contact.Loeschung_Ausgefuehrt_Am__c,
            Contact.Loeschanfrage_Prozess__c,
            Contact.Loeschanfrage_Benachrichtigung_Zuletzt__c,
            // Rev 2 (O-4): internes Buchungsfeld — gleiche FLS-Regel wie
            // die übrigen Anfragede-Felder (nur via PS sichtbar).
            Contact.Loeschanfrage_Consent_Vorher__c
        };
    }

    @isTest
    static void ac8_ohnePS_noch_mitPS_sichtbar() {
        User u = mkUser('ak8544n');
        insert u;

        // Precondition: Objektzugriff besteht — sonst bestünden die Feld-
        // Asserts für den falschen Grund (Haus SCRUM449/416).
        System.runAs(u) {
            System.assertEquals(true, Contact.SObjectType.getDescribe().isAccessible(),
                'Precondition: Standard-Profil hat Contact-Objektzugriff');
        }

        // NEGATIV (AK8): kein PS — alle 9 Anfrage-/Speicher-Felder + 531-Consent-Feld weder
        // lesbar noch schreibbar.
        System.runAs(u) {
            for (Schema.SObjectField feld : requestFields()) {
                Schema.DescribeFieldResult d = feld.getDescribe();
                System.assertEquals(false, d.isAccessible(),
                    'AK8: ' + d.getName() + ' ohne PS unsichtbar');
                System.assertEquals(false, d.isUpdateable(),
                    'AK8: ' + d.getName() + ' ohne PS nicht schreibbar');
            }
            System.assertEquals(false,
                Contact.MarketingConsentStatus__c.getDescribe().isAccessible(),
                'AK8: Consent-Feld (SCRUM531) ohne PS unsichtbar');
        }

        // Positiv-Gewaehrung: PS per NAME abfragen (Metadaten — existiert in
        // jeder Org mit deploytem Ticket, nicht org-abhaengig wie ein fester
        // User). PSA-Insert ausserhalb runAs (MIXED-DML).
        PermissionSet psWrite = [
            SELECT Id FROM PermissionSet WHERE Name = 'SCRUM544_Loeschanfrage_Write' LIMIT 1
        ];
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psWrite.Id);

        // POSITIV (DoD-Paar): mit Write-PS sind alle 9 Anfrage-/Speicher-Felder LESBAR.
        // 8 reguläre Felder sind zusätzlich schreibbar; das Formula-Feld
        // Loeschanfrage_Faellig_am__c ist ein berechneter Lesewert (Eingang +
        // 30) und per Plattform-Natur nie updateable — deshalb dort nur der
        // Access-Assert.
        System.runAs(u) {
            for (Schema.SObjectField feld : requestFields()) {
                Schema.DescribeFieldResult d = feld.getDescribe();
                System.assertEquals(true, d.isAccessible(),
                    'Mit SCRUM544_Loeschanfrage_Write: ' + d.getName() + ' sichtbar');
                if (d.getName() != 'Loeschanfrage_Faellig_am__c') {
                    System.assertEquals(true, d.isUpdateable(),
                        'Mit SCRUM544_Loeschanfrage_Write: ' + d.getName() + ' schreibbar');
                } else {
                    System.assertEquals(false, d.isUpdateable(),
                        'Formula-Feld ' + d.getName() + ' ist berechnet, nie schreibbar');
                }
            }
        }
    }
}