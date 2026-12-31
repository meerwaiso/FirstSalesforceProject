/**
 * [SCRUM-578] Tester-Ergaenzung zur Developer-Suite
 * (SCRUM578_AttendanceQualificationTest.testFls_salesSeesQualificationNotFailures).
 *
 * Pruefframe Architect (Jira 25249): FLS-Negativ (Viewer-PS:
 * Qualifikations-Status/Gueltigkeit lesbar, Fehler-/Teilnahmefelder nicht;
 * Vertrieb nie Fehler/Nichtteilnahme). Describe-basiert, Describe MUSS
 * inside runAs erzeugt werden (Developer-Befund 2: aussen erzeugte
 * Snapshots spiegeln den Running-User).
 *
 * Diese Klasse prueft die GANZE Feldgrenze der 578-PS-Serie gegen die XML:
 * - ohne PS: alle drei Objekte geschlossen (577-Befund: OWD gewaehrt keine
 *   Objekt-Permission ohne Profil/PS-Eintrag).
 * - Trainer-PS (578): Attendance-Felder editierbar, Qualification KEIN
 *   Object-Eintrag (eng halten, gemessen an der PS-XML).
 * - Viewer-PS (575): Qualification-Felder read, Attendance-OBJEKT geschlossen
 *   (die Addendum-Grenze sitzt hier doppelt).
 * - Management-PS (574): Korrektur-Edit (dokumentierte Design-Abweichung),
 *   Qualification read, Results_Closed edit.
 *
 * Nur Setup-DML (User/PSA) -> kein MIXED_DML-Risiko (Befund 3).
 *
 * @author tester-agent
 * @date 2026-12-31
 */
@isTest
private class SCRUM578_TesterAccessTest {

    private static Integer seq = 0;

    private static User mkUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        seq++;
        String stamp = DateTime.now().getTime() + '' + seq;
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Res578T' + tag,
            Alias = ('t578' + tag).length() > 8 ? ('t578' + tag).substring(0, 8) : ('t578' + tag),
            Email = 't578' + tag + stamp + '@example.invalid',
            Username = 't578' + tag + stamp + '@example.invalid',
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

    // ---- ohne PS: alle drei Objekte geschlossen ---------------------------
    @isTest
    static void testOhnePs_objekteGeschlossen() {
        User neg = mkUser('neg');
        System.runAs(neg) {
            // Describe inside runAs (Befund 2)
            System.assertEquals(false, Course_Attendance__c.sObjectType.getDescribe().isAccessible(),
                'Attendance-Objekt ohne PS geschlossen (OWD ReadWrite gewaehrt keine Objekt-Permission)');
            System.assertEquals(false, Qualification__c.sObjectType.getDescribe().isAccessible(),
                'Qualification-Objekt ohne PS geschlossen (Private OWD, kein PS-Eintrag)');
            System.assertEquals(false, Course_Date__c.sObjectType.getDescribe().isAccessible(),
                'Course_Date-Objekt ohne PS geschlossen');
        }
    }

    // ---- Trainer-PS (578): Attendance edit, Qualification KEIN Zugriff ----
    @isTest
    static void testTrainerPs_grenzen() {
        User u = mkUser('ptr');
        grantPs(u, 'SCRUM578_Training_Results');
        System.runAs(u) {
            System.assertEquals(true, Course_Attendance__c.sObjectType.getDescribe().isAccessible(),
                '578-PS: Attendance-Objekt offen (Erfassung)');
            System.assertEquals(true, Course_Attendance__c.Attended__c.getDescribe().isAccessible(),
                '578-PS: Attended sichtbar');
            System.assertEquals(true, Course_Attendance__c.Attended__c.getDescribe().isUpdateable(),
                '578-PS: Attended editierbar (Erfassung vor Close)');
            System.assertEquals(true, Course_Attendance__c.Result__c.getDescribe().isUpdateable(),
                '578-PS: Result editierbar');
            System.assertEquals(true, Course_Attendance__c.Correction_Reason__c.getDescribe().isUpdateable(),
                '578-PS: Korrektur-Grund editierbar');
            System.assertEquals(false, Qualification__c.sObjectType.getDescribe().isAccessible(),
                '578-PS: Qualification KEIN Object-Eintrag (eng halten -- Trainer darf nicht lesen)');
            System.assertEquals(true, Course_Date__c.Results_Closed__c.getDescribe().isAccessible(),
                '578-PS: Results_Closed sichtbar (Trainer schliesst seinen Termin)');
            System.assertEquals(true, Course_Date__c.Results_Closed__c.getDescribe().isUpdateable(),
                '578-PS: Results_Closed editierbar');
        }
    }

    // ---- Viewer-PS (575): Qualifikation read, Attendance geschlossen ------
    @isTest
    static void testViewerPs_grenzen() {
        User u = mkUser('pvi');
        grantPs(u, 'SCRUM575_Booking_Viewer');
        System.runAs(u) {
            System.assertEquals(true, Qualification__c.sObjectType.getDescribe().isAccessible(),
                '575-PS: Qualification-Objekt offen (Arbeitgeberseite)');
            System.assertEquals(true, Qualification__c.Valid_Until__c.getDescribe().isAccessible(),
                '575-PS: Gueltigkeit sichtbar (Addendum: Vertrieb sieht bis wann)');
            System.assertEquals(false, Qualification__c.Valid_Until__c.getDescribe().isUpdateable(),
                '575-PS: Gueltigkeit read-only');
            System.assertEquals(true, Qualification__c.Contact__c.getDescribe().isAccessible(),
                '575-PS: Person sichtbar');
            System.assertEquals(false, Course_Attendance__c.sObjectType.getDescribe().isAccessible(),
                '575-PS: Attendance-Objekt GESCHLOSSEN (Addendum: Fehler/Nichtteilnahme fuer Vertrieb nie)');
        }
    }

    // ---- Management-PS (574): Korrektur-Edit + Qualification read ---------
    @isTest
    static void testMgmtPs_grenzen() {
        User u = mkUser('pmg');
        grantPs(u, 'SCRUM574_Training_Management');
        System.runAs(u) {
            System.assertEquals(true, Course_Attendance__c.sObjectType.getDescribe().isAccessible(),
                '574-PS: Attendance-Objekt offen');
            System.assertEquals(true, Course_Attendance__c.Result__c.getDescribe().isUpdateable(),
                '574-PS: Result editierbar (Korrektur-Pfad, dokumentierte Abweichung)');
            System.assertEquals(true, Course_Attendance__c.Correction_Reason__c.getDescribe().isUpdateable(),
                '574-PS: Korrektur-Grund editierbar');
            System.assertEquals(true, Qualification__c.sObjectType.getDescribe().isAccessible(),
                '574-PS: Qualification-Objekt offen (viewAllRecords)');
            System.assertEquals(false, Qualification__c.Valid_Until__c.getDescribe().isUpdateable(),
                '574-PS: Gueltigkeit read-only (viewAll gewaehrt kein Edit)');
            System.assertEquals(true, Course_Date__c.Results_Closed__c.getDescribe().isUpdateable(),
                '574-PS: Results_Closed editierbar (Owner-Korrektur)');
        }
    }
}