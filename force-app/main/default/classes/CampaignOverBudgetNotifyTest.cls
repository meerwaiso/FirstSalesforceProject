/**
 * [SCRUM-537] Over-Budget-Benachrichtigung (T3): nur beim UEBERGANG in den
 * Over-Budget-Zustand entsteht ein Owner-Task (+ E-Mail-Versandversuch);
 * reines Speichern, Bleiben-im-Ueber-Budget und Zurueckkommen-unter-Budget
 * erzeugen nichts (ADR-6, kein Spam). buildMessage ist pur testbar
 * (Haus-Pattern SCRUM428CaseConfirmation).
 *
 * House-Shape: Business-DML unter runAs(admin()), EINE start/stop-Pair pro
 * Methode, Asserts ausserhalb. Der Task ist das testbare Artefakt; E-Mails
 * sind es in Test-Org nicht (EmailMessage 0 Zeilen, Deliverability).
 *
 * @author developer-agent
 * @date 2026-12-17
 */
@isTest
private class CampaignOverBudgetNotifyTest {

    private static User admin() {
        return new User(Id = UserInfo.getUserId());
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
        System.runAs(admin()) {
            Campaign c = mkCampaign('transition', 10000, 5000);
            insert c;
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 11400);
            Test.stopTest();
        }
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

    /** T3c: Speichern UNTERhalb des Budgets erzeugt keinen Task. */
    @isTest
    static void saveWithinBudget_noTask() {
        Id campId;
        System.runAs(admin()) {
            Campaign c = mkCampaign('within', 10000, 5000);
            insert c;
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 6000);
            Test.stopTest();
        }
        System.assertEquals(0, tasksFor(campId).size(),
            'kein Uebergang -> keine Benachrichtigung');
    }

    /** T3d: Bleiben im Ueber-Budget (11400 -> 12000) erzeugt keinen ZWEITEN
     * Task — benachrichtigt wird nur der Uebergang. Der Seed laeuft UNTER
     * Budget ein (der neue after-insert-Pfad wuerde einen ueber-Budget-Seed
     * sonst selbst benachrichtigen — das ist T3g). */
    @isTest
    static void stayOverBudget_noSecondTask() {
        Id campId;
        System.runAs(admin()) {
            Campaign c = mkCampaign('stayOver', 10000, 5000);
            insert c; // unter Budget -> kein Insert-Task
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 11400); // Uebergang
            update new Campaign(Id = campId, Actual_Costs__c = 12000); // Bleiben
            Test.stopTest();
        }
        System.assertEquals(1, tasksFor(campId).size(),
            'Uebergang erzeugt genau einen Task; true->true (11400->12000) '
                + 'keinen zweiten');
    }

    /** T3e: Zurueckkommen unter Budget (11400 -> 5000) erzeugt keinen
     * zusaetzlichen Task. Der Seed ist hier ueber-Budget — der neue
     * after-insert-Pfad erzeugt beim Anlegen bereits einen Task (T3g);
     * gemessen wird, dass der Wechsel nach UNTEN keinen zweiten erzeugt. */
    @isTest
    static void backUnderBudget_noTask() {
        Id campId;
        System.runAs(admin()) {
            Campaign c = mkCampaign('backUnder', 10000, 11400);
            insert c; // ueber Budget beim Insert -> 1 Task (T3g-Pfad)
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Actual_Costs__c = 5000);
            Test.stopTest();
        }
        System.assertEquals(1, tasksFor(campId).size(),
            'nur der Insert-Task bleibt — Uebergang nach UNten benachrichtigt '
                + 'nicht zusaetzlich');
    }

    /** T3f: Budget-Aenderung kann den Uebergang ausloesen (Kosten bleiben):
     * Budget 12000 -> 8000 bei Kosten 10000 kippt false->true. */
    @isTest
    static void budgetCut_triggersTransition() {
        Id campId;
        System.runAs(admin()) {
            Campaign c = mkCampaign('budgetCut', 12000, 10000);
            insert c;
            campId = c.Id;
            Test.startTest();
            update new Campaign(Id = campId, Planned_Budget__c = 8000);
            Test.stopTest();
        }
        System.assertEquals(1, tasksFor(campId).size(),
            'Budget-Senkung in den Ueber-Budget-Zustand benachrichtigt');
    }

    /** T3g (User-Anweisung 2026-12-17): wird eine Kampagne schon UEBER
     * Budget angelegt (after insert), bekommt der Owner die
     * Benachrichtigung; ein unter-Budget-Insert erzeugt keine. */
    @isTest
    static void insertAlreadyOverBudget_notifiesOwner() {
        Id overId, underId;
        System.runAs(admin()) {
            Test.startTest();
            Campaign over = mkCampaign('insertOver', 10000, 11400);
            Campaign under = mkCampaign('insertUnder', 10000, 5000);
            insert new List<Campaign>{ over, under };
            Test.stopTest();
            overId = over.Id;
            underId = under.Id;
        }
        List<Task> overTasks = tasksFor(overId);
        System.assertEquals(1, overTasks.size(),
            'Insert ueber Budget -> genau ein Owner-Task');
        System.assertEquals('High', overTasks[0].Priority);
        System.assertEquals(0, tasksFor(underId).size(),
            'Insert unter Budget -> keine Benachrichtigung');
    }
}
