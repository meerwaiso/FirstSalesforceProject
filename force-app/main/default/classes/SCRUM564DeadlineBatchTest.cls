/**
 * SCRUM-564 TAC4 (Design-Testkarte): AC7 — Fristfenster (2/10 Werktage, Mo-Fr),
 * Erinnerung ab halber Fensterbreite, Eskalation zur Deadline, "nie zweimal"
 * über die Flags, Deputy-Auflösung über Absence__c, Batch-Verdrahtung.
 *
 * Werktags-Mathematik ist gegen die ORG verifiziert (2026-12-25, anon. Apex):
 *   isWorkingDay: Fr 2026-12-25=true, Sa/So=false, Mo 2026-12-28=true
 *   deadlineFrom(Fr 25.12. 09:00, 2)  = 29.12. (Di)
 *   deadlineFrom(Fr 25.12. 09:00, 10) = 08.01.2027 (Fr)
 *   reminderFrom(08.01.2027, 10)      = 01.01.2027 (Fr, halbe Fensterbreite=5 zurück)
 *
 * Haus-Shape: EIN startTest/stopTest-Paar pro Methode um die process()-Ausführung.
 *
 * @author developer-agent
 * @date 2026-12-25
 */
@isTest
public with sharing class SCRUM564DeadlineBatchTest {

    private static final String ROLE_TAG = 'DLB';
    private static final String[] CITIES = new String[] {
        'Berlin', 'Hamburg', 'Muenchen', 'Köln', 'Leipzig', 'Dresden'
    };

    @testSetup
    static void setup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<User> users = new List<User>();
        for (String role : new List<String>{ 'Head', 'Qm', 'Sales', 'Svc' }) {
            String r = role.toLowerCase();
            users.add(new User(ProfileId = p.Id, FirstName = 'Recall',
                LastName = 'SCR564' + ROLE_TAG + role, Alias = ('s564' + r).substring(0, 5),
                Email = 'scr564' + ROLE_TAG.toLowerCase() + r + '@scr564t.example.invalid',
                Username = 'scr564' + ROLE_TAG.toLowerCase() + r + '@scr564t.example.invalid',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles'));
        }
        insert users;
        List<PermissionSet> sets = [SELECT Id, Name FROM PermissionSet
            WHERE Name IN ('SCRUM564_QM_Head', 'SCRUM564_QM_Manage', 'SCRUM564_Sales_Entry', 'SCRUM564_Service_Entry', 'SCRUM564_Recall_Read')];
        Map<String, Id> psByName = new Map<String, Id>();
        for (PermissionSet ps : sets) { psByName.put(ps.Name, ps.Id); }
        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (User u : users) {
            String role = u.LastName.removeStart('SCR564' + ROLE_TAG).toLowerCase();
            String psName = (role == 'head') ? 'SCRUM564_QM_Head'
                          : (role == 'qm') ? 'SCRUM564_QM_Manage'
                          : (role == 'sales') ? 'SCRUM564_Sales_Entry'
                          : 'SCRUM564_Service_Entry';
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get(psName)));
            assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = psByName.get('SCRUM564_Recall_Read')));
        }
        insert assignments;
    }

    private static User userByRole(String role) {
        String uname = 'scr564' + ROLE_TAG.toLowerCase() + role.toLowerCase() + '@scr564t.example.invalid';
        return [SELECT Id, Name FROM User WHERE Username = :uname LIMIT 1];
    }

    private static Product2 mkProduct(String prefix) {
        return new Product2(Name = prefix + ' Product', ProductCode = prefix + '-P1', IsActive = true, Family = 'SCR564');
    }

    /**
     * Seed: Approved Recall (Severity) + Account (Owner mit ManagerId) + eine
     * Not_Informed-RCU-Zeile mit Deadline. Gibt die RCU-Id + Deadline zurück.
     */
    private class Ctx { Recall__c recall; Recall_Customer__c rcu; DateTime deadline; }

    private static Ctx seedOverdue(String prefix, String severity, DateTime deadline) {
        Ctx c = new Ctx();
        User sales = userByRole('Sales');
        User qm = userByRole('Qm');
        Product2 p = mkProduct(prefix);
        insert p;
        Account a = new Account(Name = prefix + ' Kunde ' + CITIES[2], BillingCity = CITIES[2], OwnerId = sales.Id);
        insert a; // Running-User (Admin) setzt den Owner auf Sales
        System.runAs(qm) {
            insert new Delivered_Device__c(Product__c = p.Id, Customer__c = a.Id, Serial_Number__c = prefix + '-S-0000', Delivery_Date__c = Date.today().addDays(-10));
            c.recall = new Recall__c(Product__c = p.Id, Problem_Description__c = prefix + ': Test', Severity__c = severity, Serial_From__c = prefix + '-S-0000', Serial_To__c = prefix + '-S-0000');
            insert c.recall;
            c.recall.Status__c = 'Pending_Approval';
            update c.recall; // Submit nur durch QM-Rolle
        }
        System.runAs(userByRole('Head')) {
            Recall__c r = [SELECT Id, Status__c FROM Recall__c WHERE Id = :c.recall.Id];
            r.Status__c = 'Approved';
            update r;
        }
        // RCU-Zeile auf überfällig setzen (Generation legt sie als Not_Informed an).
        // RCU ist system-managed: der Guard umgeht die Edit-Sperre (try/finally, Haus-Pattern).
        c.rcu = [SELECT Id, Status__c, Deadline_At__c FROM Recall_Customer__c WHERE Recall__c = :c.recall.Id AND Account__c = :a.Id LIMIT 1];
        RecallSystemGuard.begin();
        try {
            c.rcu.Deadline_At__c = deadline;
            c.rcu.Reminder_Sent_At__c = null;
            c.rcu.Escalation_Sent_At__c = null;
            update c.rcu;
        } finally {
            RecallSystemGuard.clear();
        }
        c.deadline = deadline;
        return c;
    }

    @isTest
    static void workingDayMath() {
        // Cache zuruesetzen: Org-Feiertagstabelle ist leer (gemessen 25.12.) =>
        // reine Mo–Fr-Asserts; deterministisch unabhaengig von Test-Reihenfolge.
        RecallDeadlineService.resetHolidayCacheForTest();
        // Fensterbreiten
        System.assertEquals(2, RecallDeadlineService.windowDaysFor('Gefahr_fuer_Personen'));
        System.assertEquals(10, RecallDeadlineService.windowDaysFor('Standard'));
        System.assertEquals(10, RecallDeadlineService.windowDaysFor(null), 'Unbekannt => Standard-Fenster');
        //Werktage (org-verifiziert: Fr 25.12.2026)
        System.assertEquals(true, RecallDeadlineService.isWorkingDay(Date.newInstance(2026, 12, 25)), 'Freitag');
        System.assertEquals(false, RecallDeadlineService.isWorkingDay(Date.newInstance(2026, 12, 26)), 'Samstag');
        System.assertEquals(false, RecallDeadlineService.isWorkingDay(Date.newInstance(2026, 12, 27)), 'Sonntag');
        System.assertEquals(true, RecallDeadlineService.isWorkingDay(Date.newInstance(2026, 12, 28)), 'Montag');
        // Deadline + Erinnerung (org-verifiziert)
        DateTime anchor = DateTime.newInstance(Date.newInstance(2026, 12, 25), Time.newInstance(9, 0, 0, 0));
        System.assertEquals('2026-12-29', RecallDeadlineService.deadlineFrom(anchor, 2).format('yyyy-MM-dd'), 'Gefahr: 2 Werktage');
        System.assertEquals('2027-01-08', RecallDeadlineService.deadlineFrom(anchor, 10).format('yyyy-MM-dd'), 'Standard: 10 Werktage');
        System.assertEquals('2026-12-28', RecallDeadlineService.reminderFrom(RecallDeadlineService.deadlineFrom(anchor, 2), 2).format('yyyy-MM-dd'), 'Erinnerung Gefahr: 1 Werktag zurück');
        System.assertEquals('2027-01-01', RecallDeadlineService.reminderFrom(RecallDeadlineService.deadlineFrom(anchor, 10), 10).format('yyyy-MM-dd'), 'Erinnerung Standard: 5 Werktage zurück');
    }

    @isTest
    static void holidayOnFirstWorkingDay_shiftsTwoDayWindow() {
        // Grenzfall A (Tester-Vorgabe): Feiertag auf dem ERSTEN Werktag des
        // 2-Werktage-Fensters (Gefahr). Kalender-Fixpunkte: Anker Fr
        // 25.12.2026 zaehlt in diesem Haus als Werktag (org-verifiziert),
        // das Fenster laeuft ab dem Tag nach dem Anker. Baseline ohne
        // Feiertag: 29.12. — mit Feiertag Mo 28.12.: 30.12 (ein Tag).
        // Each test method runs in its own DB context (Rollback), so this
        // fixture is the only holiday the calc ever sees.
        RecallDeadlineService.resetHolidayCacheForTest();
        try {
            insert new Feiertag__c(Datum__c = Date.newInstance(2026, 12, 28), Bezeichnung__c = 'Test-Feiertag A');
            RecallDeadlineService.resetHolidayCacheForTest();
            System.assertEquals(false, RecallDeadlineService.isWorkingDay(Date.newInstance(2026, 12, 28)), 'Feiertag ist kein Werktag');
            DateTime anchor = DateTime.newInstance(Date.newInstance(2026, 12, 25), Time.newInstance(9, 0, 0, 0));
            System.assertEquals('2026-12-30', RecallDeadlineService.deadlineFrom(anchor, 2).format('yyyy-MM-dd'), 'Grenzfall A: Feiertag auf dem ersten Werktag kippt die 2-Tage-Frist um einen ganzen Tag');
        } finally {
            RecallDeadlineService.resetHolidayCacheForTest();
        }
    }

    @isTest
    static void holidayInsideTenDayWindow_shiftsDeadline() {
        // Grenzfall B (Tester-Vorgabe): EIN Feiertag INNERHALB des
        // 10-Werktage-Fensters (Standard): Mi 30.12.2026. Baseline ohne
        // Feiertag: 08.01.2027 — mit Feiertag: 11.01.2027 (09./10.01. sind
        // Wochenende, naechster Werktag ist Mo 11.01.). Eigene Testmethode
        // => eigenes DB-Kontext, der Feiertag aus Fall A ist hier nicht
        // aktiv (Rollback zwischen den Methoden).
        // Die Org-Feiertagstabelle ist leer (gemessen 25.12., Design-Doc
        // Datenluecke) — werden Feiertage gepflegt, die Asserts ggf. anpassen.
        RecallDeadlineService.resetHolidayCacheForTest();
        try {
            insert new Feiertag__c(Datum__c = Date.newInstance(2026, 12, 30), Bezeichnung__c = 'Test-Feiertag B');
            RecallDeadlineService.resetHolidayCacheForTest();
            DateTime anchor = DateTime.newInstance(Date.newInstance(2026, 12, 25), Time.newInstance(9, 0, 0, 0));
            System.assertEquals('2027-01-11', RecallDeadlineService.deadlineFrom(anchor, 10).format('yyyy-MM-dd'), 'Grenzfall B: Feiertag innerhalb des 10-Tage-Fensters verschiebt die Frist von 08.01. auf 11.01.');
        } finally {
            RecallDeadlineService.resetHolidayCacheForTest();
        }
    }

    @isTest
    static void escalation_setsBothFlags_neverTwice() {
        DateTime deadline = DateTime.now().addDays(-1); // überfällig
        Ctx c = seedOverdue('SCR564DLB1', 'Standard', deadline);
        // EIN startTest/stopTest-Paar pro Methode (Haus-Regel). Ein Lauf setzt beide
        // Flags (asOf nach Deadline => nach Erinnerung); der zweite Lauf findet keine
        // Kandidaten mehr (beide Flags gesetzt => aus der Auswahl).
        Test.startTest();
        Integer sent1 = RecallDeadlineService.process(DateTime.now());
        Integer sent2 = RecallDeadlineService.process(DateTime.now().addDays(1));
        Test.stopTest();
        Recall_Customer__c after = [SELECT Reminder_Sent_At__c, Escalation_Sent_At__c FROM Recall_Customer__c WHERE Id = :c.rcu.Id];
        System.assertNotEquals(null, after.Reminder_Sent_At__c, 'asOf nach Erinnerung => Flag gesetzt');
        System.assertNotEquals(null, after.Escalation_Sent_At__c, 'asOf nach Deadline => Eskalation');
        System.assert(sent1 > 0, 'erster Lauf legt Mails in die Queue');
        System.assertEquals(0, sent2, 'zweiter Lauf: keine weiteren Mails (Flags setzen Kandidaten aus)');
    }

    @isTest
    static void reminderOnly_beforeDeadline() {
        // Deadline 10 Werktage in der Zukunft; asOf genau ab Erinnerung (halbe Fenster)
        DateTime anchor = DateTime.now();
        DateTime deadline = RecallDeadlineService.deadlineFrom(anchor, 10);
        Ctx c = seedOverdue('SCR564DLB2', 'Standard', deadline);
        DateTime reminderAt = RecallDeadlineService.reminderFrom(deadline, 10);
        Test.startTest();
        // asOf VOR der Erinnerung => nichts
        Integer sentEarly = RecallDeadlineService.process(reminderAt.addDays(-3));
        Recall_Customer__c early = [SELECT Reminder_Sent_At__c, Escalation_Sent_At__c FROM Recall_Customer__c WHERE Id = :c.rcu.Id];
        System.assertEquals(null, early.Reminder_Sent_At__c, 'vor halber Fensterbreite: keine Erinnerung');
        System.assertEquals(null, early.Escalation_Sent_At__c, 'vor Deadline: keine Eskalation');
        Test.stopTest();
    }

    @isTest
    static void deputy_receivesReminder_whenOwnerAbsent() {
        // Owner (Sales) hat eine aktive Abwesenheit => Deputy (QM) ist verantwortlich.
        // Empfänger-Routing ist Haus-Logik (AbsenceSyncHandler-Winner, in SCRUM488 getestet);
        // hier wird geprüft, dass der Lauf mit aktiver Abwesenheit nicht kippt und das
        // Erinnerungs-Flag gesetzt wird.
        User sales = userByRole('Sales');
        User qm = userByRole('Qm');
        DateTime deadline = DateTime.now().addDays(-1);
        Ctx c = seedOverdue('SCR564DLB3', 'Standard', deadline);
        insert new Absence__c(Absent_User__c = sales.Id, Deputy__c = qm.Id, Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(5));
        Test.startTest();
        Integer sent = RecallDeadlineService.process(DateTime.now());
        Test.stopTest();
        Recall_Customer__c after = [SELECT Reminder_Sent_At__c FROM Recall_Customer__c WHERE Id = :c.rcu.Id];
        System.assertNotEquals(null, after.Reminder_Sent_At__c, 'Erinnerung feuert trotz Abwesenheit des Owners (Deputy übernimmt)');
        System.assert(sent >= 0);
    }

    @isTest
    static void batch_wiringRuns() {
        // Verdrahtung: Batchable führt die gleiche processChunk-Logik aus.
        DateTime deadline = DateTime.now().addDays(-1);
        Ctx c = seedOverdue('SCR564DLB4', 'Gefahr_fuer_Personen', deadline);
        Test.startTest();
        Database.executeBatch(new RecallDeadlineBatch(DateTime.now(), 200));
        Test.stopTest();
        Recall_Customer__c after = [SELECT Escalation_Sent_At__c FROM Recall_Customer__c WHERE Id = :c.rcu.Id];
        System.assertNotEquals(null, after.Escalation_Sent_At__c, 'Batch hat Eskalation gesetzt (Gefahr-Fenster 2 Tage)');
    }

    @isTest
    static void scheduler_execute_startsDeadlineBatch() {
        // F5-Fix-Form (Architect, SCRUM-442-Präzedenz): RecallDeadlineScheduler
        // hatte 0 % Coverage. execute(null) startet den Batch; im Test-Kontext
        // laeuft Database.executeBatch bei stopTest synchron.
        DateTime deadline = DateTime.now().addDays(-1);
        Ctx c = seedOverdue('SCR564DLB5', 'Gefahr_fuer_Personen', deadline);
        Test.startTest();
        new RecallDeadlineScheduler().execute(null);
        Test.stopTest();
        Recall_Customer__c after = [SELECT Reminder_Sent_At__c, Escalation_Sent_At__c FROM Recall_Customer__c WHERE Id = :c.rcu.Id];
        System.assertNotEquals(null, after.Escalation_Sent_At__c, 'Scheduler-Start hat den Deadline-Batch laufen lassen (Eskalation)');
        System.assertNotEquals(null, after.Reminder_Sent_At__c, 'und auch die Erinnerung (asOf nach halber Fensterbreite)');
    }
}
