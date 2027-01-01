/**
 * [SCRUM-582] Testsuite fuer HistoricalParticipationMigration
 * (9 Methoden AC-gemappt, Design-Test-Liste). Haus-Patterns 580/581:
 * Setup-DML zuerst, Nicht-Setup-DML im runAs-Block, GENAU EIN
 * Test.startTest/stopTest-Paar pro Methode, ASCII only.
 *
 * GEMESSE Befnisse, die hier einhalten (Notizen 581/582):
 * - SYSTEM_MODE unter runAs im Test-Kontext sieht bei Private OWD
 *   nur Zeilen, die der runAs-User ueber normales Sharing sieht ->
 *   Fixture im runAs-Block des jeweiligen Users; der Batch laeuft
 *   top-level (Admin-Kontext sieht alles), der 580er-Controller
 *   als Owner (Share macht die Zeile sichtbar).
 * - Zweiter executeBatch-Call nach DML im selben Test no-ot (580er
 *   Befund) -> AC5 nutzt manuelle start()+execute()-Aufrufe.
 * - Tests koennen keine Metadaten DML'en -> die CSV-Fixtur ist
 *   deployte StaticResource (SCRUM582_HistoricalParticipations /
 *   SCRUM582_BulkFixture).
 */
@isTest
private class SCRUM582_HistoricalMigrationTest {

    private static final String SR = 'SCRUM582_HistoricalParticipations';
    private static final String SR_BULK = 'SCRUM582_BulkFixture';

    private static User mkUser(String tag) {
        User u = new User(
            Alias = 's582' + tag,
            Username = 'scr582.' + tag + '.' + DateTime.now().getTime()
                + '@example.com',
            Email = 'scr582.' + tag + '.' + DateTime.now().getTime()
                + '@example.com',
            FirstName = 'S582',
            LastName = tag,
            ProfileId = [SELECT Id FROM Profile
                         WHERE Name = 'Standard User' LIMIT 1].Id,
            LocaleSidKey = 'de_DE',
            TimeZoneSidKey = 'Europe/Berlin',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'de');
        insert u;
        return u;
    }

    private class Fixture {
        Account a;
        Account b;
        Account c;
        Contact ca;
        Contact cb;
        Contact cc;
        Course_Date__c collisionDate;
    }

    /** Fixtur: 3 Accounts + 3 Kontakte + Kurs A + Termin + LIVE-
     *  Teilnahme (Kollisions-Fall Zeile 4). Laeuft im runAs-Block
     *  des uebergebenen Users (MIXED_DML-Hausregel: Setup zuerst).
     *  Apex-Objekte sind per Value uebergeben - Rueckgabe ueber
     *  einen Holder (gemessener NPE-Befund bei Out-Param-Rueckgabe). */
    private static Fixture seedFixture(User running) {
        Fixture fx = new Fixture();
        fx.a = new Account(Name = 'c582 Fixture A AG');
        fx.b = new Account(Name = 'c582 Fixture B AG');
        fx.c = new Account(Name = 'c582 Fixture C AG');
        insert new List<Account>{fx.a, fx.b, fx.c};
        fx.ca = new Contact(LastName = 'c582 A',
            Email = 'scr582.a@example.com', AccountId = fx.a.Id);
        fx.cb = new Contact(LastName = 'c582 B',
            Email = 'scr582.b@example.com', AccountId = fx.b.Id);
        fx.cc = new Contact(LastName = 'c582 C',
            Email = 'scr582.c@example.com', AccountId = fx.c.Id);
        insert new List<Contact>{fx.ca, fx.cb, fx.cc};
        // Modell-Produkte (580-Haus-Muster): die CSV-device_model-
        // Werte muessen als Product2 existieren, damit das Mapping
        // im Batch greift (gemessen: ohne Produkte bleibt
        // Device_Model__c null und die Overview findet kein
        // Modell).
        List<Product2> existingModels = [
            SELECT Id FROM Product2
            WHERE Name IN ('SCRUM582 Modell X', 'SCRUM582 Modell Y')];
        if (existingModels.isEmpty()) {
            insert new List<Product2>{
                new Product2(Name = 'SCRUM582 Modell X',
                    IsActive = true),
                new Product2(Name = 'SCRUM582 Modell Y',
                    IsActive = true)};
        }
        Course__c kursA = new Course__c(
            Title__c = 'SCRUM582 Fixtur Kurs A',
            Price__c = 0,
            Qualification_Never_Expires__c = true);
        insert kursA;
        fx.collisionDate = new Course_Date__c(
            Course__c = kursA.Id,
            Date__c = Date.valueOf('2026-11-19'),
            Location_Type__c = 'Own_Premises',
            Capacity__c = 10);
        insert fx.collisionDate;
        // LIVE-Teilnahme (nicht migriert) auf (Kontakt C, diesen
        // Termin) -> CSV-Zeile 4 muss als Duplikat uebersprungen
        // werden.
        insert new Course_Attendance__c(
            Contact__c = fx.cc.Id,
            Course_Date__c = fx.collisionDate.Id,
            Attended__c = false,
            Result__c = 'Failed');
        return fx;
    }

    private static HistoricalParticipationMigration newBatch() {
        return new HistoricalParticipationMigration(SR);
    }

    /** Fixtur-E-Mails als Bind-Liste (Hygiene-Gate). */
    private static List<String> fixtureEmails() {
        return new List<String>{
            'scr582.a@example.com', 'scr582.b@example.com',
            'scr582.c@example.com'};
    }

    // ---- AC1: Bulk-Import, Zaehler assertiert ----------------------

    @isTest
    static void testAC1_bulkImport() {
        User running = mkUser('r1');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.capPerRun = 4;   // 8 Zeilen -> 2 Chunks
        batch.start(null);
        batch.execute(null, new List<sObject>());
        batch.execute(null, new List<sObject>());
        System.assertEquals(5, batch.cntAttendance,
            'AC1: 5 Teilnahmen importiert (Zeilen 1,2,3,7,8)');
        System.assertEquals(4, batch.cntQuals,
            'AC1: 4 Qualifikationen (Passed+Attended-Zeilen)');
        System.assertEquals(4, batch.cntShares,
            'AC1: 4 Shares in 578er-Form');
        System.assertEquals(2, batch.cntCourses,
            'AC1: Kurse B und C angelegt (A war Fixtur)');
        System.assertEquals(4, batch.cntDates,
            'AC1: 4 Termine angelegt (11-19 war Fixtur)');
    }

    // ---- AC2: keine Notification fuer vergangene Ereignisse --------

    @isTest
    static void testAC2_noNotificationsForPast() {
        User running = mkUser('r2');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        Integer feedBefore = [SELECT COUNT() FROM FeedItem];
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        Integer feedAfter = [SELECT COUNT() FROM FeedItem];
        System.assertEquals(feedBefore, feedAfter,
            'AC2: Migration erzeugt keine FeedItems/Notifications');
        // 580er-Expiration-Kandidaten: fuer das migrierte Fenster
        // findet der Batch nichts (Is_Migrated-Filter, Zeile 60).
        List<String> fixtureEmails = fixtureEmails();
        Integer notMigratedInWindow = [
            SELECT COUNT() FROM Qualification__c
            WHERE Is_Migrated__c = false
            AND Contact__r.Email IN :fixtureEmails
            AND Valid_Until__c >= TODAY
            AND Valid_Until__c <= NEXT_N_MONTHS:3];
        System.assertEquals(0, notMigratedInWindow,
            'AC2: keine nicht-migrierte Qualifikation im '
                + 'Erinnerungsfenster der Fixtur');
    }

    // ---- AC3: gueltig sichtbar + im Overview gezaehlt --------------

    @isTest
    static void testAC3_validVisibleAndCounted() {
        User running = mkUser('r3');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        System.runAs(running) {   // Kontoeigentuemer = running (Fixtur)
            Test.startTest();
            QualificationOverviewController.Overview ov =
                QualificationOverviewController.getOverview(fx.a.Id);
            Test.stopTest();
            System.assertEquals('OK', ov.status,
                'AC3: Owner sieht Overview');
            Boolean modelXFound = false;
            for (QualificationOverviewController.ModelRow m
                    : ov.models) {
                if (m.modelName == 'SCRUM582 Modell X') {
                    modelXFound = true;
                    System.assertEquals(false, m.gapFlag,
                        'AC3: Modell X hat aktive (migrierte) '
                            + 'Qualifikationen - kein Gap');
                    System.assert(m.headcount >= 1,
                        'AC3: Headcount >= 1 fuer Modell X');
                }
            }
            System.assert(modelXFound,
                'AC3: Modell X im Overview (migrierte Zeilen '
                    + 'zaehlen, 580er-Seam)');
        }
    }

    // ---- AC4: abgelaufen nur Historie + Gap-Flag -------------------

    @isTest
    static void testAC4_expiredHistoryOnly() {
        User running = mkUser('r4');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        // Shares existieren (Manual-Form, nur Manual zaehlen -
        // Owner-Zeile ist Platform-Plumbing).
        Integer manualShares = [
            SELECT COUNT() FROM Qualification__Share
            WHERE RowCause = 'Manual'
            AND ParentId IN (SELECT Id FROM Qualification__c
                             WHERE Is_Migrated__c = true
                             AND Contact__r.Email IN
                                 :fixtureEmails())];
        System.assertEquals(4, manualShares,
            'AC4: Manual-Shares fuer die migrierten Qualifikationen '
                + 'von Kontakt A (Zeilen 1, 8) und B (Zeilen 2, 7)');
        // Gap-Logik (25265(b)): Account B, Modell X = Historie plus
        // 0 aktive -> Gap-Flag; Modell Y = aktiv -> kein Gap.
        System.runAs(running) {   // Kontoeigentuemer = running (Fixtur)
            Test.startTest();
            QualificationOverviewController.Overview ov =
                QualificationOverviewController.getOverview(fx.b.Id);
            Test.stopTest();
            System.assertEquals('OK', ov.status);
            for (QualificationOverviewController.ModelRow m
                    : ov.models) {
                if (m.modelName == 'SCRUM582 Modell X') {
                    System.assertEquals(true, m.gapFlag,
                        'AC4: Modell X (abgelaufen, Historie) -> '
                            + 'Gap-Flag per 25265(b)');
                } else if (m.modelName == 'SCRUM582 Modell Y') {
                    System.assertEquals(false, m.gapFlag,
                        'AC4: Modell Y (gueltig) -> kein Gap');
                }
            }
        }
    }

    // ---- AC5: idempotenter Re-Run ----------------------------------

    @isTest
    static void testAC5_idempotentRerun() {
        User running = mkUser('r5');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        Integer attAfterRun1 = batch.cntAttendance;
        Integer qualAfterRun1 = batch.cntQuals;
        // Zweiter Lauf: manuell (der executeBatch-Zweit-Call im
        // selben Test no-otet - 580er Befund).
        HistoricalParticipationMigration batch2 = newBatch();
        batch2.start(null);
        batch2.execute(null, new List<sObject>());
        System.assertEquals(0, batch2.cntAttendance,
            'AC5: zweiter Lauf insertet keine Teilnahmen');
        System.assertEquals(0, batch2.cntQuals,
            'AC5: zweiter Lauf insertet keine Qualifikationen');
        System.assertEquals(6, batch2.skipDuplicate,
            'AC5: 5 Importzeilen + 1 Fixtur-LIVE-Kollisionszeile '
                + 'als Duplikat erkannt');
        // Zeilenzahlen unveraendert in der Org.
        Integer attTotal = [SELECT COUNT() FROM Course_Attendance__c
            WHERE Contact__r.Email IN :fixtureEmails()];
        System.assertEquals(6, attTotal,
            'AC5: 5 importierte + 1 Fixtur-LIVE-Teilnahme');
    }

    // ---- Unaufloesbare Person + Live-Kollision ---------------------

    @isTest
    static void testUnresolvedPersonAndCollision() {
        User running = mkUser('r6');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        System.assertEquals(1, batch.skipUnresolved,
            'Unbekannte E-Mail -> Skip');
        System.assertEquals(1, batch.skipDuplicate,
            'Live-Teilnahme auf (Kontakt, Termin) -> Skip');
        System.assert(!batch.failDetails.isEmpty(),
            'Skip-Gruende im Report (Zeilennummern)');
        Boolean unresolvedReported = false;
        Boolean dupReported = false;
        for (String d : batch.failDetails) {
            if (d.contains('nicht aufloesbar')) {
                unresolvedReported = true;
            }
            if (d.contains('Duplikat')) {
                dupReported = true;
            }
        }
        System.assert(unresolvedReported,
            'Report nennt unaufloesbare Person');
        System.assert(dupReported, 'Report nennt Duplikat');
    }

    // ---- Mapping-Widrigkeit (578-VR) -------------------------------

    @isTest
    static void testMappingInconsistency() {
        User running = mkUser('r7');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        System.assertEquals(1, batch.skipMapping,
            'Passed ohne Attendance -> Skip (578-VR)');
        // Besuchter Fehlschlag (Zeile 3: ja+Failed) ist importiert.
        // Auf den eigenen Kurs B eingegrenzt (Org-Overlay fremder
        // Testlaeufe sonst mitgezogen - gemessener Befund).
        List<Course_Attendance__c> failedAtt = [
            SELECT Id, Result__c, Attended__c, Is_Migrated__c
            FROM Course_Attendance__c
            WHERE Contact__r.Email IN :fixtureEmails()
            AND Result__c = 'Failed'
            AND Course_Date__r.Course__r.Title__c
                = 'SCRUM582 Fixtur Kurs B'];
        System.assertEquals(1, failedAtt.size(),
            'besuchter Fehlschlag importiert (legitime Historie)');
        System.assertEquals(true, failedAtt[0].Is_Migrated__c);
        // Keine Qualifikation fuer diese Teilnahme.
        Integer qualForFailed = [
            SELECT COUNT() FROM Qualification__c
            WHERE Attendance__c = :failedAtt[0].Id];
        System.assertEquals(0, qualForFailed,
            'Failed-Zeile bringt keine Qualifikation');
    }

    // ---- Bulk-Limits (Haus-547-Skala) ------------------------------

    @isTest
    static void testBulk_Limits() {
        User running = mkUser('r8');
        List<Contact> bulkContacts = new List<Contact>();
        Account bulkAcc = new Account(Name = 'c582 Bulk AG');
        System.runAs(running) {
            insert bulkAcc;
            for (Integer i = 1; i <= 3; i++) {
                bulkContacts.add(new Contact(
                    LastName = 'c582 Bulk' + i,
                    Email = 'scr582.bulk' + i + '@example.com',
                    AccountId = bulkAcc.Id));
            }
            insert bulkContacts;
        }
        HistoricalParticipationMigration batch =
            new HistoricalParticipationMigration(SR_BULK);
        Limits.getCpuTime();
        Test.startTest();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        Test.stopTest();
        System.assertEquals(600, batch.processed,
            'Bulk: 600 Zeilen verarbeitet');
        System.assertEquals(600, batch.cntAttendance,
            'Bulk: 600 Teilnahmen');
        System.assertEquals(300, batch.cntQuals,
            'Bulk: 300 Qualifikationen (Passed-Zeilen)');
        System.assertEquals(0, batch.skipDuplicate
            + batch.skipUnresolved + batch.skipMapping,
            'Bulk: keine Skips erwartet');
        System.assert(Limits.getCpuTime() < 30000,
            'Bulk: CPU-Limit weit unterschritten');
    }

    // ---- SCRUM-585: Modell-Mapping folgt der QUELLZEILE --------
    //
    // Falsifizierung zum Index-Mismatch: 'quals' ist eine
    // GEFILTERTE Teilmenge von 'attRows'. Vor dem Fix bekam die
    // Qual von Zeile 7/8 das Modell von Zeile 3/4 (null) - die
    // Nicht-Qual-Zeilen stehen VOR den Qual-Zeilen und haben kein
    // Modell. Die Fixtur deckt genau diese Reihenfolge ab.

    @isTest
    static void testSCRUM585_modelMappingFollowsSourceRow() {
        User running = mkUser('r10');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        HistoricalParticipationMigration batch = newBatch();
        batch.start(null);
        batch.execute(null, new List<sObject>());
        System.assertEquals(4, batch.cntQuals,
            '585: 4 Qualifikationen (Zeilen 1, 2, 7, 8)');
        List<Qualification__c> qs = [
            SELECT Id, Device_Model__r.Name, Contact__r.Email,
                   Course__r.Title__c,
                   Attendance__r.Course_Date__r.Date__c
            FROM Qualification__c
            WHERE Is_Migrated__c = true
            AND Contact__r.Email IN :fixtureEmails()];
        System.assertEquals(4, qs.size(),
            '585: 4 migrierte Qualifikationen');
        Map<String, String> modelByEmailDate =
            new Map<String, String>();
        for (Qualification__c q : qs) {
            // (Gemessen: Date + String anhaengt ' 00:00:00' an -
            // ISO-Schitt vor dem ersten Leerzeichen.)
            String dateIso = String.valueOf(
                q.Attendance__r.Course_Date__r.Date__c);
            if (dateIso != null && dateIso.contains(' ')) {
                dateIso = dateIso.substring(0,
                    dateIso.indexOf(' '));
            }
            modelByEmailDate.put(
                q.Contact__r.Email + '|' + q.Course__r.Title__c
                    + '|' + dateIso,
                q.Device_Model__r != null
                    ? q.Device_Model__r.Name : null);
        }
        // Zeile 1: (a, Kurs A, 2026-11-05) -> Modell X
        System.assertEquals('SCRUM582 Modell X',
            modelByEmailDate.get(
                'scr582.a@example.com|SCRUM582 Fixtur Kurs A'
                    + '|2026-11-05'),
            '585: Zeile 1 behaelt ihr eigenes Modell');
        // Zeile 2: (b, Kurs A, 2026-11-05) -> Modell X
        System.assertEquals('SCRUM582 Modell X',
            modelByEmailDate.get(
                'scr582.b@example.com|SCRUM582 Fixtur Kurs A'
                    + '|2026-11-05'),
            '585: Zeile 2 behaelt ihr eigenes Modell');
        // Zeile 7: (b, Kurs C, 2026-12-03) -> Modell Y - VOR ihr
        // steht Zeile 3 (Failed, OHNE Modell): der Index-Mismatch
        // des alten Codes lieferte hier null.
        System.assertEquals('SCRUM582 Modell Y',
            modelByEmailDate.get(
                'scr582.b@example.com|SCRUM582 Fixtur Kurs C'
                    + '|2026-12-03'),
            '585: Zeile 7 behaelt ihr eigenes Modell (Falsifizierung '
                + 'zum Index-Mismatch - Nicht-Qual-Zeile davor)');
        // Zeile 8: (a, Kurs B, 2026-12-10) -> Modell X - VOR ihr
        // steht Zeile 4 (nein, OHNE Modell).
        System.assertEquals('SCRUM582 Modell X',
            modelByEmailDate.get(
                'scr582.a@example.com|SCRUM582 Fixtur Kurs B'
                    + '|2026-12-10'),
            '585: Zeile 8 behaelt ihr eigenes Modell (Falsifizierung '
                + 'zum Index-Mismatch)');
    }

    // ---- Guard-systemWrite-Escape ----------------------------------

    @isTest
    static void testGuardSystemWrite() {
        User running = mkUser('r9');
        Fixture fx;
        System.runAs(running) {
            fx = seedFixture(running);
        }
        // System-Pfad: Is_Migrated=true besteht unter systemWrite
        // (die User-Seite/Blockade deckt der bestehende 578er-Test).
        AttendanceResultGuard.systemWrite = true;
        try {
            Course_Attendance__c a2 = new Course_Attendance__c(
                Contact__c = fx.ca.Id,
                Course_Date__c = fx.collisionDate.Id,
                Attended__c = true,
                Result__c = 'Passed',
                Is_Migrated__c = true);
            insert a2;
            System.assertNotEquals(null, a2.Id,
                'systemWrite: Migrations-Insert besteht');
        } finally {
            AttendanceResultGuard.systemWrite = false;
        }
    }
}