/**
 * [SCRUM-577] Tester-Ergaenzung zur Developer-Suite
 * (SCRUM577_ViabilityRebookingTest.testFls_negativeAccess).
 *
 * Pruefframe Architect (Jira 25242): Negativ-Zugriffstest (ohne PS: Decision
 * nicht editierbar). Describe-basiert (Haus-575/576: runAs enforcet im
 * Test-Kontext keine Object-Permissions; CLI-User ist Admin-Profil ->
 * isUpdateable immer true, Developer-Notiz 6 -- runAs Standard-User ist die
 * verlaessliche Probe).
 *
 * Diese Klasse prueft die GANZE Feldgrenze der 577-PS gegen die XML:
 * - ohne PS: Objekte per OWD erreichbar, aber Decision/Marker/
 *   Program_Owner/Rebooking_Of als Felder unsichtbar (Custom-Field-FLS).
 * - 577-PS: Decision read+edit; Marker/Program_Owner/Rebooking_Of read only.
 * - 574-PS: Decision read-only (Developer-Entscheid 'read for visibility'),
 *   Program_Owner editierbar (Pflege-Zustaendigkeit 574).
 *
 * Nur Setup-DML (User/PSA), keine Business-DML -> kein MIXED_DML-Risiko.
 *
 * @author tester-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM577_TesterAccessTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Viab577T' + tag,
            Alias = ('t577' + tag).length() > 8 ? ('t577' + tag).substring(0, 8) : ('t577' + tag),
            Email = 't577' + tag + stamp + '@example.invalid',
            Username = 't577' + tag + stamp + '@example.invalid',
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

    // ---- ohne PS: Objekte UND Felder geschlossen --------------------------
    // GEMESSEN (Iteration 1): isAccessible spiegelt die Objekt-Permission aus
    // Profil/PS -- OWD Read gewaehrt KEINEN Objektzugriff ohne Permission.
    // Die Objekt-Grenze ist die schaerfere Aussage; die Feld-Asserts
    // beantworten woertlich den Pruefframe ("Decision nicht editierbar").
    @isTest
    static void testOhnePs_feldgrenzen() {
        User neg = mkUser('neg');
        System.runAs(neg) {
            System.assertEquals(false, Course_Date__c.sObjectType.getDescribe().isAccessible(),
                'Course_Date-Objekt ohne PS geschlossen (Objekt-Permission fehlt; OWD gewaehrt keinen Zugriff)');
            System.assertEquals(false, Course_Date__c.Decision__c.getDescribe().isAccessible(),
                'Decision ohne PS unsichtbar (Custom-Field-FLS, nie geerbt)');
            System.assertEquals(false, Course_Date__c.Viability_Notified__c.getDescribe().isAccessible(),
                'Marker ohne PS unsichtbar');
            System.assertEquals(false, Course__c.sObjectType.getDescribe().isAccessible(),
                'Course-Objekt ohne PS geschlossen');
            System.assertEquals(false, Course__c.Program_Owner__c.getDescribe().isAccessible(),
                'Program Owner ohne PS unsichtbar');
            System.assertEquals(false, Booking__c.sObjectType.getDescribe().isAccessible(),
                'Booking-Objekt ohne PS geschlossen');
            System.assertEquals(false, Booking__c.Rebooking_Of__c.getDescribe().isAccessible(),
                'Rebooking-Link ohne PS unsichtbar');
        }
    }

    // ---- 577-PS: Decision edit, Rest read-only ----------------------------
    @isTest
    static void testPs577_grenzen() {
        User u = mkUser('p577');
        grantPs(u, 'SCRUM577_Viability_Control');
        System.runAs(u) {
            System.assertEquals(true, Course_Date__c.Decision__c.getDescribe().isAccessible(),
                '577-PS: Decision sichtbar');
            System.assertEquals(true, Course_Date__c.Decision__c.getDescribe().isUpdateable(),
                '577-PS: Decision editierbar (Entscheider-Person)');
            System.assertEquals(true, Course_Date__c.Viability_Notified__c.getDescribe().isAccessible(),
                '577-PS: Marker sichtbar');
            System.assertEquals(false, Course_Date__c.Viability_Notified__c.getDescribe().isUpdateable(),
                '577-PS: Marker read-only (system-verwaltet)');
            System.assertEquals(true, Course__c.Program_Owner__c.getDescribe().isAccessible(),
                '577-PS: Program Owner sichtbar');
            System.assertEquals(false, Course__c.Program_Owner__c.getDescribe().isUpdateable(),
                '577-PS: Program Owner read-only (Pflege liegt bei 574)');
            System.assertEquals(true, Booking__c.Rebooking_Of__c.getDescribe().isAccessible(),
                '577-PS: Rebooking-Link sichtbar (Audit-Spur)');
            System.assertEquals(false, Booking__c.Rebooking_Of__c.getDescribe().isUpdateable(),
                '577-PS: Rebooking-Link read-only (nur Engine setzt ihn)');
        }
    }

    // ---- 574-PS: Decision read-only, Program Owner edit -------------------
    @isTest
    static void testPs574_grenzen() {
        User u = mkUser('p574');
        grantPs(u, 'SCRUM574_Training_Management');
        System.runAs(u) {
            System.assertEquals(true, Course_Date__c.Decision__c.getDescribe().isAccessible(),
                '574-PS: Decision sichtbar (read-enable nach Developer-Entscheid)');
            System.assertEquals(false, Course_Date__c.Decision__c.getDescribe().isUpdateable(),
                '574-PS: Decision NICHT editierbar (edit nur in 577-PS)');
            System.assertEquals(true, Course__c.Program_Owner__c.getDescribe().isUpdateable(),
                '574-PS: Program Owner editierbar (Pflege)');
            System.assertEquals(true, Course_Date__c.Viability_Notified__c.getDescribe().isAccessible(),
                '574-PS: Marker sichtbar');
            System.assertEquals(false, Course_Date__c.Viability_Notified__c.getDescribe().isUpdateable(),
                '574-PS: Marker read-only');
        }
    }
}