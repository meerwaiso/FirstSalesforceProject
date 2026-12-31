/**
 * [SCRUM-574] Tester-Ergaenzung zur Developer-Suite (SCRUM574_CourseCatalogueTest).
 *
 * Prueffrahmen Architect (Jira 25204): "Negativaccess-Test gegen einen
 * eingeschraenkten Nutzer ohne Viewer-PS bzw. ohne Absence-Zugang".
 * Die Developer-Suite deckt "ohne PS" ab; hier die Viewer-PS-Semantik:
 *   1. Viewer liest optionale Felder (PS fieldPermissions read), aber
 *      Edit und Create werden verweigert (objectPermissions nur Read).
 *   2. Viewer: Absence__c-Felder UNSICHTBAR (PO: Abwesenheitsdaten intern),
 *      mit Kontrollgruppe Management-PS (Probe kann also fehlschlagen, B10).
 *
 * Struktur exakt nach dem bewaehrten Developer-Muster
 * testFls_ohnePs_feldInvisibleUndEditVerweigert: Setup-DML (User/PSA) zuerst,
 * Business-Fixtures INNERHALB runAs(mgr), Asserts INNERHALB runAs(viewer) —
 * vermeidet MIXED_DML_OPERATION (Developer-Notizen, gemessen 31.12.).
 *
 * @author tester-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM574_TesterAccessTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String raw = 't574' + tag;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Course574T' + tag,
            Alias = raw.length() > 8 ? raw.substring(0, 8) : raw,
            Email = 't574' + tag + stamp + '@example.invalid',
            Username = 't574' + tag + stamp + '@example.invalid',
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
    static void testViewer_liestOptionaleFelder_editUndCreateVerweigert() {
        // Setup-DML zuerst (Haus-Muster): Trainer (fuer G1), Viewer, Manager.
        User trainer = mkUser('vt');
        User viewer = mkUser('vv');
        User mgr = mkUser('vm');
        grantPs(viewer, 'SCRUM574_Training_Viewer');
        grantPs(mgr, 'SCRUM574_Training_Management');

        Course_Date__c d;
        // Fixtures als Manager (Management-PS hat Create/Edit) — Business-DML
        // innerhalb runAs, Guards laufen unter Nutzer-FLS (Design 574).
        System.runAs(mgr) {
            Course__c c = new Course__c(Title__c = 'Tester Viewer Kurs', Price__c = 100,
                                        Qualification_Valid_Months__c = 6);
            insert c;
            insert new Course_Trainer__c(Course__c = c.Id, Trainer__c = trainer.Id);
            d = new Course_Date__c(
                Course__c = c.Id, Date__c = Date.today().addDays(10),
                Location_Type__c = 'Own_Premises', Trainer__c = trainer.Id,
                Capacity__c = 5, Min_Participants__c = 2);
            insert d;
        }

        System.runAs(viewer) {
            // Precondition (Haus 459): Objekt lesbar via OWD Read + PS-Read,
            // sonst bestuenden die Feld-Asserts aus dem falschen Grund.
            Course_Date__c readD = [SELECT Id, Capacity__c, Trainer__c, Min_Participants__c
                                    FROM Course_Date__c WHERE Id = :d.Id];
            System.assertEquals(5, Integer.valueOf(readD.Capacity__c),
                'Precondition: Viewer liest den Termin');

            // Optionale Felder sichtbar (Viewer-PS fieldPermissions read).
            System.assertEquals(true, Course_Date__c.Min_Participants__c.getDescribe().isAccessible(),
                'Viewer: Min_Participants__c muss sichtbar sein');
            System.assertEquals(true, Course_Date__c.Trainer__c.getDescribe().isAccessible(),
                'Viewer: Trainer__c muss sichtbar sein');
            System.assertEquals(true, Course__c.Qualification_Valid_Months__c.getDescribe().isAccessible(),
                'Viewer: Qualification_Valid_Months__c muss sichtbar sein');

            // Edit verweigert (objectPermissions nur Read).
            Boolean threwEdit = false;
            try {
                readD.Capacity__c = 9;
                update readD;
            } catch (DmlException e) {
                threwEdit = true;
            }
            System.assert(threwEdit, 'Viewer darf Course_Date__c nicht editieren');

            // Create verweigert.
            Boolean threwCreate = false;
            try {
                insert new Course__c(Title__c = 'Viewer sneaks a course', Price__c = 1);
            } catch (DmlException e) {
                threwCreate = true;
            }
            System.assert(threwCreate, 'Viewer darf keine Kurse anlegen');
        }
    }

    @isTest
    static void testViewer_absenceUnsichtbar_managementSichtbar() {
        User viewer = mkUser('va');
        User mgr = mkUser('vm2');
        grantPs(viewer, 'SCRUM574_Training_Viewer');
        grantPs(mgr, 'SCRUM574_Training_Management');

        System.runAs(viewer) {
            System.assertEquals(false, Absence__c.Start__c.getDescribe().isAccessible(),
                'Viewer: Abwesenheitsdaten muessen unsichtbar sein (PO: intern nur)');
        }
        // Kontrollgruppe: dieselbe Probe muss fuer Management-PS positiv sein.
        System.runAs(mgr) {
            System.assertEquals(true, Absence__c.Start__c.getDescribe().isAccessible(),
                'Kontrollgruppe: Management-PS gewaehrt Absence-Lese-FLS');
        }
    }
}