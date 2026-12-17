/**
 * [SCRUM-537] Over-Budget-Benachrichtigung (T3): nur beim UEBERGANG in den
 * Over-Budget-Zustand entsteht ein Owner-Task (+ E-Mail-Versandversuch);
 * reines Speichern, Bleiben-im-Ueber-Budget und Zurueckkommen-unter-Budget
 * erzeugen nichts (ADR-6, kein Spam). buildMessage ist pur testbar
 * (Haus-Pattern SCRUM428CaseConfirmation).
 *
 * House-Shape: Business-DML UND Verifikations-SOQL unter runAs(Test-User
 * mit Marketing-PS), EINE start/stop-Pair pro Methode. Der Task ist das
 * testbare Artefakt; E-Mails sind es in Test-Org nicht (EmailMessage 0
 * Zeilen, Deliverability).
 *
 * [SCRUM-537 Prod-Fix, 17.12.] Bisher runAs(admin()) = CI-/Prod-Validate-
 * User: der hat KEINE FLS auf Planned_Budget__c/Actual_Costs__c (Prod-Run
 * 50139352156: 6x "fields being inaccessible on Sobject Campaign"; Probe
 * 17.12. in Test-Org bestaetigt: SOQL/DML unter User ohne PS -> "No such
 * column" bzw. "inaccessible", obwohl das Feld existiert — Haus-Regel).
 * Jetzt mkNotifyUser(): Standard-Profil + SCRUM537_Marketing_Campaigns +
 * Marketing-Flag (Runde 3: ohne Flag ist Campaign-Object-Edit gedeckelt).
 * Auch tasksFor() laeuft UNTER runAs — Verifikations-Abfragen ausserhalb
 * liefen als Running-User ohne FLS und waren in Prod-Validate rot.
 *
 * @author developer-agent
 * @date 2026-12-17
 */
@isTest
private class CampaignOverBudgetNotifyTest {

    /** Test-User fuer T3 (Prod-Fix): Campaign-CRUD + Feld-FLS ueber das
     * Marketing-PS; Marketing-Flag gemessen noetig (Runde 3). Setup-DML
     * (User + PSA) VOR dem runAs-Block (MIXED_DML-Haus-Regel). */
    private static User mkNotifyUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Notify' + tag,
            Alias = 'n537' + tag,
            Email = 's537n' + tag + '_' + stamp + '@example.invalid',
            Username = 's537n' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true
        );
        insert u; // Setup-DML zuerst (MIXED_DML-Haus-Regel)
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name = 'SCRUM537_Marketing_Campaigns'
                                  LIMIT 1];
        System.assertEquals(1, ps.size(),
            'precondition: SCRUM537_Marketing_Campaigns deployed');
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = ps[0].Id); // Setup-DML
        return u;
    }

    private static Campaign mkCampaign(String tag, Decimal budget,
                                       Decimal costs) {
        Campaign c = new Campaign(Name = 'V537 ' + tag,
                                  StartDate = Date.today().addDays(-30));
        c.Planned_Budget__c = budget;
        c.Actual_Costs__c = costs;
        return c;
    }

    private static List<Task> tasksFor(Id campId) {
        return [SELECT Id, OwnerId, Subject, Priority, Status, WhatId
                FROM Task WHERE WhatId = :campId];
    }

    /** T3a: buildMessage pur — Zahlen im Text, null bei fehlender Adresse. */
    @isTest
    static void buildMessage_pureAndNullSafe() {
        Messaging.SingleEmailMessage m =
            CampaignOverBudgetNotifier.buildMessage(
                'owner@example.com', 'Max Mustermann', 'GC Product Webinar',
                '10000', '11400', '14.0');
        System.assertNotEquals(null, m, 'gueltige Adresse -> Message');
        System.assert(m.getSubject().contains('GC Product Webinar'),
            'Betreff nennt die Kampagne');
        System.assert(m.getPlainTextBody().contains('11400'),
            'Body nennt die IST-Kosten');
        System.assert(m.getPlainTextBody().contains('10000'),
            'Body nennt das Budget');

        System.assertEquals(null,
            CampaignOverBudgetNotifier.buildMessage(null, 'Max', 'K',
                '1', '2', '3'),
            'keine Adresse -> keine Message (nur Task bleibt)');
        System.assertEquals(null,
            CampaignOverBudgetNotifier.buildMessage('   ', 'Max', 'K',
                '1', '2', '3'),
            'leere Adresse -> keine Message');
    }

    /** T3b: Uebergang unter->ueber erzeugt GEN EINEN Task fuer den Owner. */
    @isTest
    static void transitionToOverBudget_createsExactlyOneTask() {
        Id campId;
        User u = mkNotifyUser('b'); // Setup-DML VOR dem runAs-Block
        System.runAs(u) {
            Campaign c = mkCampaign('transition', 10000, 5000);
            insert c;
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 11400);
            Test.stopTest();
            // Verifikation UNTER runAs: tasksFor() SOQLt; ausserhalb
            // haette der Running-User ohne FLS gearbeitet (Prod-Fix).
            List<Task> tasks = tasksFor(campId);
            System.assertEquals(1, tasks.size(),
                'Uebergang false->true erzeugt genau einen Task (kein Spam)');
            Task t = tasks[0];
            System.assertEquals('High', t.Priority, 'AC: Owner soll reagieren — High');
            System.assertEquals('Not Started', t.Status);
            System.assert(t.Subject.contains('V537 transition'),
                'Betreff nennt die Kampagne: ' + t.Subject);
            System.assertNotEquals(null, t.OwnerId, 'Task hat einen Owner');
        }
    }

    /** T3c: Speichern UNTERhalb des Budgets erzeugt keinen Task. */
    @isTest
    static void saveWithinBudget_noTask() {
        Id campId;
        User u = mkNotifyUser('c');
        System.runAs(u) {
            Campaign c = mkCampaign('within', 10000, 5000);
            insert c;
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 6000);
            Test.stopTest();
            System.assertEquals(0, tasksFor(campId).size(),
                'kein Uebergang -> keine Benachrichtigung');
        }
    }

    /** T3d: Bleiben im Ueber-Budget (11400 -> 12000) erzeugt keinen ZWEITEN
     * Task — benachrichtigt wird nur der Uebergang. Der Seed laeuft UNTER
     * Budget ein (der neue after-insert-Pfad wuerde einen ueber-Budget-Seed
     * sonst selbst benachrichtigen — das ist T3g). */
    @isTest
    static void stayOverBudget_noSecondTask() {
        Id campId;
        User u = mkNotifyUser('d');
        System.runAs(u) {
            Campaign c = mkCampaign('stayOver', 10000, 5000);
            insert c; // unter Budget -> kein Insert-Task
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 11400); // Uebergang
            update new Campaign(Id = campId, Actual_Costs__c = 12000); // Bleiben
            Test.stopTest();
            System.assertEquals(1, tasksFor(campId).size(),
                'Uebergang erzeugt genau einen Task; true->true (11400->12000) '
                + 'keinen zweiten');
        }
    }

    /** T3e: Zurueckkommen unter Budget (11400 -> 5000) erzeugt keinen
     * zusaetzlichen Task. Der Seed ist hier ueber-Budget — der neue
     * after-insert-Pfad erzeugt beim Anlegen bereits einen Task (T3g);
     * gemessen wird, dass der Wechsel nach UNTEN keinen zweiten erzeugt. */
    @isTest
    static void backUnderBudget_noTask() {
        Id campId;
        User u = mkNotifyUser('e');
        System.runAs(u) {
            Campaign c = mkCampaign('backUnder', 10000, 11400);
            insert c; // ueber Budget beim Insert -> 1 Task (T3g-Pfad)
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 5000);
            Test.stopTest();
            System.assertEquals(1, tasksFor(campId).size(),
                'nur der Insert-Task bleibt — Uebergang nach UNten benachrichtigt '
                + 'nicht zusaetzlich');
        }
    }

    /** T3f: Budget-Aenderung kann den Uebergang ausloesen (Kosten bleiben):
     * Budget 12000 -> 8000 bei Kosten 10000 kippt false->true. */
    @isTest
    static void budgetCut_triggersTransition() {
        Id campId;
        User u = mkNotifyUser('f');
        System.runAs(u) {
            Campaign c = mkCampaign('budgetCut', 12000, 10000);
            insert c;
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Planned_Budget__c = 8000);
            Test.stopTest();
            System.assertEquals(1, tasksFor(campId).size(),
                'Budget-Senkung in den Ueber-Budget-Zustand benachrichtigt');
        }
    }

    /** T3g (User-Anweisung 2026-12-17): wird eine Kampagne schon UEBER
     * Budget angelegt (after insert), bekommt der Owner die
     * Benachrichtigung; ein unter-Budget-Insert erzeugt keine. */
    @isTest
    static void insertAlreadyOverBudget_notifiesOwner() {
        Id overId, underId;
        User u = mkNotifyUser('g');
        System.runAs(u) {
            Test.startTest();
            Campaign over = mkCampaign('insertOver', 10000, 11400);
            Campaign under = mkCampaign('insertUnder', 10000, 5000);
            insert new List<Campaign>{ over, under };
            Test.stopTest();
            overId = over.Id;
            underId = under.Id;
            List<Task> overTasks = tasksFor(overId);
            System.assertEquals(1, overTasks.size(),
                'Insert ueber Budget -> genau ein Owner-Task');
            System.assertEquals('High', overTasks[0].Priority);
            System.assertEquals(0, tasksFor(underId).size(),
                'Insert unter Budget -> keine Benachrichtigung');
        }
    }
}