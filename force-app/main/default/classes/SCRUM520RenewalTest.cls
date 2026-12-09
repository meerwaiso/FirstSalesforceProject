/**
 * [SCRUM-520] Service-Logik-Tests: AC1 (Anlegen), AC2 (Idempotenz), AC3 (Sync),
 * AC4 (non-Closed-Won), AC6 (Bestandsfälle/Boundary), Bulk 200.
 *
 * Fixture-Regeln (Haus SCRUM-442 Cause B / 467 / 504):
 * - User + PermissionSetAssignment werden im System-Kontext STRIKT VOR jeder
 *   Business-DML angelegt („a User cannot grant himself a PSA").
 * - Jede DML/SOQL, die die neuen Felder berührt, läuft unter DEMSELBEN
 *   runAs-User („one static closer") — CI RunLocalTests wirft sonst MIXED_DML.
 * - Der Fixture-User traegt SCRUM520_TestObjectAccess (Objekt-CRUD + Read/Edit
 *   aller anderen Opportunity-Felder fuer die Trigger-Kette, Haus-Messung 467)
 *   + SCRUM520_Renewal_Rep (Edit Vertragsende) + SCRUM520_Renewal_Write
 *   (Mechanismus-Felder — der Rebuilder laeuft im FLS-Kontext des Users, B11).
 * - AC4 „cancelled" mappt auf non-Closed-Won: in der Org gibt es keinen
 *   'Cancelled'-Stage (Befund B2, gemessen 2026-12-09).
 *
 * @author developer-agent
 * @date 2026-12-09
 */
@isTest
private class SCRUM520RenewalTest {

    private static User closer = null;
    private static Integer n = 0;

    private static void initCloser(String tag) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String stamp = String.valueOf(System.now().getTime());
        String t = tag.replace(' ', '').replace('-', '');
        closer = new User(
            ProfileId = p.Id,
            LastName = 'Scr520F',
            Alias = 'scr520',
            Email = 'scr520fix_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            Username = 'scr520fix_' + t + '_' + stamp + '_' + (n++) + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles'
        );
        insert closer;
        for (String psName : new String[] {
                'SCRUM520_TestObjectAccess',
                'SCRUM520_Renewal_Rep',
                'SCRUM520_Renewal_Write' }) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :psName LIMIT 1];
            System.assert(ps != null, 'precondition: Permission Set ' + psName + ' ist deployed');
            insert new PermissionSetAssignment(AssigneeId = closer.Id, PermissionSetId = ps.Id);
        }
    }

    private static Id mkWonDeal(String name, Date endDate, Id accountId, Decimal amount) {
        Opportunity o = new Opportunity(
            Name = name,
            StageName = 'Closed Won',
            CloseDate = Date.today(),
            AccountId = accountId,
            Amount = amount,
            Contract_End_Date__c = endDate
        );
        insert o;
        return o.Id;
    }

    // AC1 + AC6: Won-Deal mit Vertragsende im Fenster -> Renewal + Task,
    // gleicher Owner, gleiches Konto, vorheriger Betrag, verlinkt aufs Original.
    @isTest
    static void ac1_wonDealInWindow_createsRenewalAndTask() {
        initCloser('ac1');
        Id accId = null;
        Id origId = null;
        System.runAs(closer) {
            Account a = new Account(Name = 'TEST-520-AC1');
            insert a;
            accId = a.Id;
            origId = mkWonDeal('TEST-520-AC1-Original', Date.today().addDays(30),
                               accId, 5000.00);
        }
        System.assertNotEquals(null, origId, 'Setup: Original-Deal angelegt');

        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
        }

        System.runAs(closer) {
            Opportunity[] renewals = [
                SELECT Id, Name, OwnerId, AccountId, Amount, StageName, CloseDate,
                       Contract_End_Date__c, Renewal_Source__c, Is_Renewal__c
                FROM Opportunity
                WHERE Renewal_Source__c = :origId
            ];
            System.assertEquals(1, renewals.size(), 'AC1: genau eine Renewal pro Original-Deal');
            Opportunity r = renewals[0];
            System.assertEquals(closer.Id, r.OwnerId, 'AC1: gleicher Owner');
            System.assertEquals(accId, r.AccountId, 'AC1: gleiches Konto');
            System.assertEquals(5000.00, r.Amount, 'AC1: vorheriger Betrag als Startpunkt');
            System.assertEquals(true, r.Is_Renewal__c, 'AC1: Renewal-Indikator gesetzt');
            System.assertEquals(Date.today().addDays(30), r.Contract_End_Date__c,
                'AC1/ADR-3: Vertragsende gespiegelt');
            System.assertEquals('Prospecting', r.StageName, 'AC1: erster Pipeline-Stage');
            System.assertEquals(Date.today().addDays(30), r.CloseDate,
                'AC1: CloseDate = Vertragsende (Pflichtfeld, Design-Lücke gefüllt)');
            System.assert(r.Name.startsWith('Renewal: '), 'AC1: Name verlinkt optisch: ' + r.Name);

            Task[] tasks = [
                SELECT Id, OwnerId, WhatId, ActivityDate, Status, Subject
                FROM Task
                WHERE WhatId = :r.Id
            ];
            System.assertEquals(1, tasks.size(), 'AC1: Anruf-Task angelegt');
            System.assertEquals(closer.Id, tasks[0].OwnerId, 'AC1: Task dem Rep zugewiesen');
            System.assertEquals(r.Id, tasks[0].WhatId, 'AC1: Task hängt an der Renewal (B3)');
            System.assertEquals(Date.today().addDays(30), tasks[0].ActivityDate,
                'AC1: Tasktermin = Vertragsende');
            System.assertEquals('Not Started', tasks[0].Status);
            System.assert(tasks[0].Subject.startsWith('Renewal-Anruf: '),
                'AC1: Betreff: ' + tasks[0].Subject);
        }
    }

    // AC2: Mehrfachlauf legt KEINE Duplikate an (Renewal noch Task).
    @isTest
    static void ac2_secondRun_noDuplicateRenewalOrTask() {
        initCloser('ac2');
        Id accId = null;
        Id origId = null;
        System.runAs(closer) {
            Account a = new Account(Name = 'TEST-520-AC2');
            insert a;
            accId = a.Id;
            origId = mkWonDeal('TEST-520-AC2-Original', Date.today().addDays(45),
                               accId, 2500.00);
        }
        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
            SCRUM520RenewalRebuilder.run();
            SCRUM520RenewalRebuilder.run();
        }
        System.runAs(closer) {
            Opportunity[] renewals = [SELECT Id FROM Opportunity
                                      WHERE Renewal_Source__c = :origId];
            System.assertEquals(1, renewals.size(),
                'AC2: drei Läufe -> weiterhin genau eine Renewal');
            Task[] tasks = [SELECT Id FROM Task WHERE WhatId = :renewals[0].Id];
            System.assertEquals(1, tasks.size(), 'AC2: weiterhin genau ein Task');
        }
    }

    // AC3 + AC2: Vertragsende geändert -> Renewal-Spiegel und Task termin
    // ziehen nach, ohne Duplikat.
    @isTest
    static void ac3_dateChange_syncsRenewalAndTask() {
        initCloser('ac3');
        Id accId = null;
        Id origId = null;
        System.runAs(closer) {
            Account a = new Account(Name = 'TEST-520-AC3');
            insert a;
            accId = a.Id;
            origId = mkWonDeal('TEST-520-AC3-Original', Date.today().addDays(30),
                               accId, 1000.00);
        }
        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
        }
        // FRESH sObject (Id + geschriebenenes Feld) — Haus-Befund SCRUM-459.
        System.runAs(closer) {
            update new Opportunity(Id = origId,
                                   Contract_End_Date__c = Date.today().addDays(75));
        }
        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
        }
        System.runAs(closer) {
            Opportunity[] renewals = [
                SELECT Id, Contract_End_Date__c FROM Opportunity
                WHERE Renewal_Source__c = :origId
            ];
            System.assertEquals(1, renewals.size(), 'AC2: Datumsänderung ohne Duplikat');
            System.assertEquals(Date.today().addDays(75), renewals[0].Contract_End_Date__c,
                'AC3: Renewal spiegelt das neue Datum');
            Task[] tasks = [SELECT Id, ActivityDate FROM Task
                            WHERE WhatId = :renewals[0].Id];
            System.assertEquals(1, tasks.size(), 'AC3: kein Zweite-Task');
            System.assertEquals(Date.today().addDays(75), tasks[0].ActivityDate,
                'AC3: Tasktermin zieht nach');
        }
    }

    // AC4: non-Closed-Won-Deal (hier: Prospecting) wird nie Renewal-Kandidat —
    // „cancelled" mappt laut B2 auf non-Closed-Won.
    @isTest
    static void ac4_openDeal_noRenewal() {
        initCloser('ac4');
        Id accId = null;
        Id origId = null;
        System.runAs(closer) {
            Account a = new Account(Name = 'TEST-520-AC4');
            insert a;
            accId = a.Id;
            Opportunity o = new Opportunity(
                Name = 'TEST-520-AC4-Open',
                StageName = 'Prospecting',
                CloseDate = Date.today().addDays(30),
                AccountId = accId,
                Amount = 750.00,
                Contract_End_Date__c = Date.today().addDays(10)
            );
            insert o;
            origId = o.Id;
        }
        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
            Opportunity[] renewals = [SELECT Id FROM Opportunity
                                      WHERE Renewal_Source__c = :origId];
            System.assertEquals(0, renewals.size(),
                'AC4: non-Closed-Won ohne Renewal (kein Cancelled-Stage in der Org, B2)');
        }
    }

    // AC6: Boundary + Bestandsfälle — drei vor dem ersten Lauf angelegte Won-Deals
    // (+10, +90, +91): genau die beiden im Fenster (+90 inkl.) bekommen eine Renewal.
    @isTest
    static void ac6_backlogAndBoundary_onlyInRangeGetsRenewal() {
        initCloser('ac6');
        Id accId = null;
        Id in1 = null;
        Id edge = null;
        Id out = null;
        System.runAs(closer) {
            Account a = new Account(Name = 'TEST-520-AC6');
            insert a;
            accId = a.Id;
            in1 = mkWonDeal('TEST-520-AC6-In', Date.today().addDays(10), accId, 100.00);
            edge = mkWonDeal('TEST-520-AC6-Edge', Date.today().addDays(90), accId, 200.00);
            out = mkWonDeal('TEST-520-AC6-Out', Date.today().addDays(91), accId, 300.00);
        }
        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
        }
        System.runAs(closer) {
            Opportunity[] renewals = [
                SELECT Id, Renewal_Source__c FROM Opportunity
                WHERE Renewal_Source__c IN :new List<Id>{ in1, edge, out }
            ];
            System.assertEquals(2, renewals.size(),
                'AC6: +10 und +90 (Grenze inkl.) bekommen eine Renewal, +91 nicht');
            Set<Id> sources = new Set<Id>();
            for (Opportunity r : renewals) {
                sources.add(r.Renewal_Source__c);
            }
            System.assertEquals(true, sources.contains(in1), 'AC6: +10 erfasst');
            System.assertEquals(true, sources.contains(edge), 'AC6: +90 (Grenze) erfasst');
            System.assertEquals(false, sources.contains(out), 'AC6: +91 nicht erfasst');
        }
    }

    // Scheduler-Pfad (Haus-SCRUM504 Zeile 291-296): execute(null) startet den
    // Rebuilder. Ohne diesen Test bleibt SCRUM520RenewalScheduler ungesetzt in
    // der Coverage (gemessen 2026-12-09: Klasse fehlte im Coverage-Report).
    @isTest
    static void scheduler_execute_runsRebuilder() {
        initCloser('sched');
        Id accId = null;
        Id origId = null;
        System.runAs(closer) {
            Account a = new Account(Name = 'TEST-520-SCHED');
            insert a;
            accId = a.Id;
            origId = mkWonDeal('TEST-520-SCHED-Original', Date.today().addDays(60),
                               accId, 3000.00);
        }
        // execute(null) UNTER demselben runAs(closer): der Rebuilder laeuft
        // hier synchron (kein Batch -> kein async-Trenner wie bei Haus 504),
        // sonst MIXED_DML gegen die Setup-DML aus initCloser (gemessen).
        Test.startTest();
        System.runAs(closer) {
            new SCRUM520RenewalScheduler().execute(null);
        }
        Test.stopTest();
        System.runAs(closer) {
            Opportunity[] renewals = [SELECT Id, Is_Renewal__c FROM Opportunity
                                      WHERE Renewal_Source__c = :origId];
            System.assertEquals(1, renewals.size(),
                'Scheduler-Lauf hat die Renewal angelegt');
            System.assertEquals(true, renewals[0].Is_Renewal__c);
        }
    }

    // Bulk: 200 Won-Deals in EINEM Insert (Haus-Regel: separate Inserts =
    // separate Trigger-Invocationen) -> 200 Renewals + 200 Tasks, Limits offen.
    @isTest
    static void bulk_200Deals_allGetRenewalAndTask() {
        initCloser('bulk');
        // NUR 10 Accounts fuer 200 Deals: der Account-Trigger von SCRUM-497
        // (CustomerDuplicateGuardTrigger -> CustomerDuplicateService.pairsFor)
        // ist O(n^2) ueber die Insert-Gruppe — 200 Accounts verbrannten >10s
        // CPU (LimitException, Stacktrace gemessen 2026-12-09). Die Bulk-AC
        // verlangt 200 DEALS, nicht 200 Konten; 20 Deals je Konto.
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 10; i++) {
            accounts.add(new Account(Name = 'TEST-520-BULK-Kunde-' + i));
        }
        // Struktur wie Haus-SCRUM504 ac9 (gemessen 2026-12-09): die schwere
        // DML (200 Accounts + 200 Deals, JEWEELS EIN bulked Insert — Haus-Regel:
        // separate Inserts = separate Trigger-Invocationen) laeuft AUSSERHALB
        // des Messfensters; Test.startTest/stopTest gibt es nur EIN MAL pro
        // Test-Methode (zweite startTest-Paare werfen "FinalException: Testing
        // already started", gemessen) und umschliessen hier nur den Rebuilder.
        // Der Rebuilder-Insert von 200 Renewals feuert die komplette
        // Opportunity-Trigger-Kette erneut — das ist der teilseste Teil und
        // bekommt den frischen 10s-Rahmen.
        System.runAs(closer) {
            insert accounts;
        }
        List<Opportunity> deals = new List<Opportunity>();
        for (Integer i = 0; i < 200; i++) {
            deals.add(new Opportunity(
                Name = 'TEST-520-BULK-Deal-' + i,
                StageName = 'Closed Won',
                CloseDate = Date.today(),
                AccountId = accounts[Math.mod(i, 10)].Id,
                Amount = 1000.00 + i,
                Contract_End_Date__c = Date.today().addDays(45)
            ));
        }
        System.runAs(closer) {
            insert deals;
        }
        Test.startTest();
        System.runAs(closer) {
            SCRUM520RenewalRebuilder.run();
        }
        Test.stopTest();
        System.runAs(closer) {
            Opportunity[] renewals = [SELECT Id, Is_Renewal__c FROM Opportunity
                                      WHERE Is_Renewal__c = true];
            System.assertEquals(200, renewals.size(), 'Bulk: 200 Renewals angelegt');
            Integer taskCount = [SELECT COUNT() FROM Task
                                 WHERE WhatId IN :renewals];
            System.assertEquals(200, taskCount, 'Bulk: 200 Tasks angelegt');
        }
    }
}