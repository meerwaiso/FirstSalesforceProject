/**
 * [SCRUM-537] Backfill (T4): kopiert Standard-Kosten NUR wo das Custom-Feld
 * null ist, recomputet die Rollup-Werte, ist ein zweiter Lauf ein No-op
 * (keine Doppel-Benachrichtigung), und der Uebergang fuer Bestandskampagnen
 * feuert die Owner-Benachrichtigung ueber den Trigger (ADR-6).
 *
 * processChunk ist die testbare Naht (Haus SCRUM-495): Fixture-Scope direkt,
 * ohne Org-Bestand und ohne QueryLocator. EINE start/stop-Pair pro Methode.
 *
 * [SCRUM-537 Prod-Fix, 17.12.] Bisher runAs(admin()) + Verifikations-SOQL
 * (requery/freshChunk/Task-Query) TEILWEISE AUSSERHALB von runAs: in der
 * Prod-Validate lief das als Running-User OHNE FLS auf den neuen Feldern
 * (Prod-Run 50139352156: 5x "No such column 'Planned_Budget__c'" bzw.
 * "fields being inaccessible on Sobject Campaign/Lead"; Probe 17.12. in
 * Test-Org bestaetigt: User ohne PS -> genau diese Fehler, obwohl die
 * Felder existieren). Jetzt: mkRollupUser-Pattern (Standard-Profil +
 * SCRUM381_LeadFollowUp + SCRUM537_Marketing_Campaigns + Marketing-Flag),
 * GESAMTER Testkoerper — Seed, processChunk UND Verifikation — unter
 * runAs(dieses Users).
 *
 * @author developer-agent
 * @date 2026-12-17
 */
@isTest
private class CampaignRollupBackfillTest {

    /** Test-User fuer T4 (Prod-Fix), Pattern aus CampaignRollupServiceTest:
     * 381-PS grantet Opportunity.Loss_Reason__c (T4d-Kontext), 537-PS
     * grantet Campaign-Felder + Lead.Campaign__c; Marketing-Flag noetig
     * fuer Campaign-Object-Edit (Runde 3). Setup-DML VOR dem runAs-Block
     * (MIXED_DML-Haus-Regel). */
    private static User mkRollupUser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User'
                     LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User u = new User(
            ProfileId = p.Id,
            LastName = 'Backfill' + tag,
            Alias = 'b537' + tag,
            Email = 's537bf' + tag + '_' + stamp + '@example.invalid',
            Username = 's537bf' + tag + '_' + stamp + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE rejected in this org (416)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', // UTC rejected here (416)
            UserPermissionsMarketingUser = true
        );
        insert u; // Setup-DML zuerst (MIXED_DML-Haus-Regel)
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet
                                  WHERE Name IN
                                    ('SCRUM381_LeadFollowUp',
                                     'SCRUM537_Marketing_Campaigns')];
        System.assertEquals(2, ps.size(),
            'precondition: beide PS deployed (381 + 537)');
        List<PermissionSetAssignment> assigns = new List<PermissionSetAssignment>();
        for (PermissionSet s : ps) {
            assigns.add(new PermissionSetAssignment(
                AssigneeId = u.Id, PermissionSetId = s.Id));
        }
        insert assigns; // Setup-DML
        return u;
    }

    private static List<Campaign> freshChunk(Set<Id> ids) {
        return [SELECT Id, Name, BudgetedCost, ActualCost,
                       Planned_Budget__c, Actual_Costs__c
                FROM Campaign WHERE Id IN :ids];
    }

    private static Campaign requery(Id campId) {
        return [SELECT Id, Planned_Budget__c, Actual_Costs__c, Over_Budget__c,
                       Leads_Sourced__c, Converted_Leads__c, Won_Revenue__c
                FROM Campaign WHERE Id = :campId LIMIT 1];
    }

    /** T4a: erster Lauf kopiert die Kosten, ueber-Budget-Kampagne bekommt
     * genau einen Owner-Task, unter-Budget-Kampagne keinen; Rollup = 0/0/0. */
    @isTest
    static void firstRun_copiesAndNotifiesOverBudgetOnly() {
        Id c1, c2;
        User ru = mkRollupUser('a'); // Setup-DML VOR dem runAs-Block
        System.runAs(ru) {
            List<Campaign> seeds = new List<Campaign>{
                new Campaign(Name = 'V537 bf over',
                             BudgetedCost = 10000, ActualCost = 11400),
                new Campaign(Name = 'V537 bf under',
                             BudgetedCost = 25000, ActualCost = 23500)
            };
            insert seeds;
            c1 = seeds[0].Id;
            c2 = seeds[1].Id;
            Test.startTest();
            CampaignRollupBackfill.processChunk(freshChunk(new Set<Id>{c1, c2}));
            Test.stopTest();
            // Verifikation UNTER runAs (Prod-Fix): freshChunk/requery und
            // die Task-Queries SOQLen die neuen Felder.
            Campaign over = requery(c1);
            System.assertEquals(10000, over.Planned_Budget__c.intValue(),
                'BudgetedCost -> Planned_Budget__c kopiert');
            System.assertEquals(11400, over.Actual_Costs__c.intValue(),
                'ActualCost -> Actual_Costs__c kopiert');
            System.assertEquals(true, over.Over_Budget__c,
                '11400 > 10000 -> ueber Budget');
            System.assertEquals(0, over.Leads_Sourced__c.intValue(),
                'Rollup lief: keine Leads (0/0/0 wie gemessene Org-Lage)');
            System.assertEquals(0, over.Won_Revenue__c.intValue());

            List<Task> tasksOver = [SELECT Id FROM Task WHERE WhatId = :c1];
            System.assertEquals(1, tasksOver.size(),
                'Uebergang aus dem Backfill feuert GEN ONE Owner-Benachrichtigung');

            Campaign under = requery(c2);
            System.assertEquals(25000, under.Planned_Budget__c.intValue());
            System.assertEquals(23500, under.Actual_Costs__c.intValue());
            System.assertEquals(false, under.Over_Budget__c);
            List<Task> tasksUnder = [SELECT Id FROM Task WHERE WhatId = :c2];
            System.assertEquals(0, tasksUnder.size(),
                'unter Budget -> keine Benachrichtigung');
        }
    }

    /** T4b: Idempotenz — zweiter Lauf kopiert nichts und erzeugt keinen
     * zweiten Task (keine Doppel-Benachrichtigung). */
    @isTest
    static void secondRun_idempotent_noDuplicateTask() {
        Id c1;
        User ru = mkRollupUser('b');
        System.runAs(ru) {
            Campaign seed = new Campaign(Name = 'V537 bf idem',
                                         BudgetedCost = 10000,
                                         ActualCost = 11400);
            insert seed;
            c1 = seed.Id;
            Test.startTest();
            CampaignRollupBackfill.processChunk(freshChunk(new Set<Id>{c1}));
            // zweiter Lauf ueber den FRISCHEN Stand: Custom-Felder sind jetzt
            // gesetzt -> Kopie uebersprungen -> kein Trigger -> kein Job.
            CampaignRollupBackfill.processChunk(freshChunk(new Set<Id>{c1}));
            Test.stopTest();
            Campaign after = requery(c1);
            System.assertEquals(10000, after.Planned_Budget__c.intValue(),
                'Wert stabil nach zweitem Lauf');
            System.assertEquals(11400, after.Actual_Costs__c.intValue());
            List<Task> tasks = [SELECT Id FROM Task WHERE WhatId = :c1];
            System.assertEquals(1, tasks.size(),
                'zweiter Lauf erzeugt KEINE doppelte Benachrichtigung');
        }
    }

    /** T4c: gesetzte Custom-Felder werden NICHT ueberschrieben. */
    @isTest
    static void presetCustomFields_notOverwritten() {
        Id c1;
        User ru = mkRollupUser('c');
        System.runAs(ru) {
            Campaign seed = new Campaign(Name = 'V537 bf preset',
                                         BudgetedCost = 999, ActualCost = 888);
            seed.Planned_Budget__c = 5000; // bereits gepflegt
            insert seed;
            c1 = seed.Id;
            Test.startTest();
            CampaignRollupBackfill.processChunk(freshChunk(new Set<Id>{c1}));
            Test.stopTest();
            Campaign after = requery(c1);
            System.assertEquals(5000, after.Planned_Budget__c.intValue(),
                'gesetztes Budget bleibt — Backfill kopiert nur in leere Felder');
            System.assertEquals(888, after.Actual_Costs__c.intValue(),
                'leeres IST-Feld wird aus ActualCost gefuellt');
        }
    }

    /** T4d: Rollup-Werte nach dem Backfill korrekt (Leads + won-Deal). */
    @isTest
    static void rollupValues_recomputedByBackfill() {
        Id c1, dealId;
        User ru = mkRollupUser('d');
        System.runAs(ru) {
            Campaign seed = new Campaign(Name = 'V537 bf rollup',
                                         BudgetedCost = 1000,
                                         ActualCost = 400);
            insert seed;
            c1 = seed.Id;
            Account acc = new Account(Name = 'V537 bf acc');
            insert acc;
            Test.startTest();
            List<Lead> leads = new List<Lead>{
                new Lead(Company = 'V537', LastName = 'BF1',
                         Status = 'Open - Not Contacted', Campaign__c = c1),
                new Lead(Company = 'V537', LastName = 'BF2',
                         Status = 'Open - Not Contacted', Campaign__c = c1)
            };
            insert leads;
            Opportunity won = new Opportunity(Name = 'V537 bf won',
                                              AccountId = acc.Id,
                                              StageName = 'Closed Won',
                                              Amount = 1000,
                                              CloseDate = Date.today());
            won.CampaignId = c1;
            insert won;
            dealId = won.Id;
            CampaignRollupBackfill.processChunk(freshChunk(new Set<Id>{c1}));
            Test.stopTest();
            Campaign after = requery(c1);
            System.assertEquals(2, after.Leads_Sourced__c.intValue(),
                'beide Leads gezaehlt');
            System.assertEquals(1000, after.Won_Revenue__c.intValue(),
                'won-Deal als Revenue gerechnet');
            System.assertEquals(400, after.Actual_Costs__c.intValue(),
                'Kosten kopiert');
            System.assertEquals(false, after.Over_Budget__c,
                '400 < 1000 -> nicht ueber Budget');
        }
    }

    /** T4e: Kompletter Batch-Pfad (start -> execute -> finish) ueber
     * runOnce() — Haus-Form AccountLastContactRebuilder/CommissionStatement-
     * Rebuilder. Zwei Aeste: ohne Kampagnen (SeeAllData=false) -> null und
     * KEIN Batch; mit Kampagne -> Batch-Id und der Batch kopiert die Kosten
     * (deckt start/execute/finish ab — Validate 0AfWU00000e1Z4j0AE:
     * 54,3 % Coverage, runOnce()+Batch-Interface blieben untestet).
     * Haus-Regel: GEN EINE startTest/stopTest-Pair pro Methode — der erste
     * Lauf (0AfWU00000e1ayT0AQ) hatte zwei Paele -> FinalException
     * 'Testing already started' und coverage blieb bei 68,6 %. */
    @isTest
    static void runOnce_andFullBatchPath() {
        User ru = mkRollupUser('e');
        System.runAs(ru) {
            // Ast 1: keine Kampagne im Test-Kontext -> null, kein Batch.
            // runOnce() kehrt VOR executeBatch zurueck — kein Test-Block
            // noetig. (QueryLocator laeuft SYSTEM_MODE, Unabhaengig vom
            // User — der Ast bleibt trotzdem unter runAs fuer Einheitlichkeit.)
            String idEmpty = CampaignRollupBackfill.runOnce();
            System.assertEquals(null, idEmpty,
                'keine Kampagnen -> runOnce gibt null zurueck');
            // Ast 2: mit Kampagne -> Batch-Id; EINE Pair, stopTest laeuft den
            // Batch synchron.
            Id c1;
            Campaign seed = new Campaign(Name = 'V537 bf runonce',
                                         BudgetedCost = 10000,
                                         ActualCost = 11400);
            insert seed;
            c1 = seed.Id;
            Test.startTest();
            String batchId = CampaignRollupBackfill.runOnce();
            Test.stopTest();
            System.assertNotEquals(null, batchId,
                'Kampagne vorhanden -> Batch gestartet');
            Campaign after = requery(c1);
            System.assertEquals(10000, after.Planned_Budget__c.intValue(),
                'Batch-Pfad start/execute kopiert die Kosten');
            System.assertEquals(11400, after.Actual_Costs__c.intValue());
            List<Task> tasks = [SELECT Id FROM Task WHERE WhatId = :c1];
            System.assertEquals(1, tasks.size(),
                'Uebergang ueber den echten Batch-Pfad: genau ein Owner-Task');
        }
    }
}