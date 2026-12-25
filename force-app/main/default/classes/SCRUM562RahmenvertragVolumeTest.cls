/**
 * [SCRUM-562] SCRUM562RahmenvertragVolumeTest — Volumen-Recalc (Design
 * Technischer Abnahme-Check 1/2/3 + Bulk): Gruppenumfang, Ausschluss
 * inkl. Teilbaum, Korrektur bei Amount-/Stage-/CloseDate-Änderung und
 * Löschung, Backfill bereits gewonnener Deals, abgelaufene Verträge
 * frieren ein, Bulk-Verhalten.
 *
 * House-Pattern SCRUM509DiscountApprovalTest / 553: User+PSA nur in
 * @testSetup (MIXED_DML_OPERATION, gemessen 442 Cause E), Testmethoden
 * machen null User/PSA-DML; Business-DML auf den neuen Objekten IMMER in
 * runAs(PS-User) — der Test-Runner hat auf neuen Objekten kein CRUD
 * (gemessen 509, 2026-12-06). Recalc-SOQL/DML sind SYSTEM_MODE, daher
 * ist der Service-Aufruf kontextunabhängig.
 */
@isTest
private class SCRUM562RahmenvertragVolumeTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'scr562_volrep@scr562.example.invalid';
        User rep = new User(ProfileId = p.Id, LastName = 'SCRUM562VolFixture', Alias = 's562vol',
            Email = uname, Username = uname, EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Europe/Berlin');
        insert rep;
        PermissionSet ps = [SELECT Id FROM PermissionSet
                            WHERE Name = 'SCRUM562_Rahmenvertraege_Sales' LIMIT 1];
        System.assert(ps != null, 'precondition: SCRUM562_Rahmenvertraege_Sales deployed');
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps.Id);
        // Haus-467: Opportunity-Updates (IsClosed/Amount) laufen über die
        // orgweite AfterUpdate-Kette (USER-Mode-FLS) — fixture users brauchen
        // die Test-ObjectAccess-PS (Laufzeit-Befund 707WU00001ce4I0).
        PermissionSet ps467 = [SELECT Id FROM PermissionSet
                               WHERE Name = 'SCRUM467_TestObjectAccess' LIMIT 1];
        System.assert(ps467 != null, 'precondition: SCRUM467_TestObjectAccess deployed');
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps467.Id);
        // Haus-459: die AfterUpdate-Kette liest ausserdem Followup_Obligation__c-
        // Felder (recalculate Q2) — 467/520 geben nur Objekt-CRUD, KEINE
        // Feldrechte auf diesem Objekt (Laufzeit-Befund 707WU00001cdsfJ:
        // 'No such column Opportunity__c'). Die 459-Read-PS deckt genau
        // diese Felder (Opportunity__c/Status__c/Due_Date__c/Completed_Date__c).
        PermissionSet ps459 = [SELECT Id FROM PermissionSet
                               WHERE Name = 'SCRUM459_FollowupMonitoring_Read' LIMIT 1];
        System.assert(ps459 != null, 'precondition: SCRUM459_FollowupMonitoring_Read deployed');
        insert new PermissionSetAssignment(AssigneeId = rep.Id, PermissionSetId = ps459.Id);
    }

    private static User fixtureUser(String role) {
        // Username MUSS dem @testSetup-Präfix dieser Klasse entsprechen
        // (scr562_volrep/lvlrep/histrep — Drift hier kostete den ersten
        // Testlauf: 'List has no rows for assignment to SObject').
        List<User> found = [SELECT Id FROM User
                            WHERE Username = :('scr562_vol' + role + '@scr562.example.invalid') LIMIT 1];
        System.assert(!found.isEmpty(), 'PRECONDITION: @testSetup fixture user missing');
        return found[0];
    }

    private static Rahmenvertrag__c mkContract(Id kunde, Date start, Date ende, Decimal zugesagt) {
        return new Rahmenvertrag__c(Kunde__c = kunde, Start_Datum__c = start,
                                    Ende_Datum__c = ende, Zugesagtes_Volumen_EUR__c = zugesagt);
    }

    // ---------- 1+3: Won-Chancen zählen automatisch; Backfill; Korrekturen ----------
    @isTest
    static void wonDealsCountBackfillAndCorrections() {
        User rep = fixtureUser('rep');
        Id parentId = null; Id contractId = null; Id dealId = null;
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Vol Parent');
            insert parent;
            parentId = parent.Id;
            Rahmenvertrag__c v = mkContract(parentId, Date.today().addDays(-10),
                                            Date.today().addDays(355), 200000);
            insert v;
            contractId = v.Id;
            // Backfill (Scope 10): Deal wurde VOR dem Vertrag gewonnen —
            // der Recalc bei Vertrags-Insert muss ihn zählen.
            Opportunity backfill = new Opportunity(Name = 'V562 backfill', AccountId = parentId,
                                                   StageName = 'Closed Won',
                                                   CloseDate = Date.today().addDays(-5),
                                                   Amount = 50000);
            insert backfill;
            dealId = backfill.Id;
        }
        // Trigger-Enqueue läuft über den Vertrag-Insert; für die sync-
        // Semantik hier der direkte Service-Aufruf (SYSTEM_MODE).
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(50000, v.Erreichtes_Volumen_EUR__c,
                'AC1/Scope10: the pre-existing won deal counts from the start.');
        }
        // Korrektur 1: Amount-Änderung
        System.runAs(rep) {
            Opportunity d = [SELECT Amount FROM Opportunity WHERE Id = :dealId];
            d.Amount = 80000;
            update d;
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(80000, v.Erreichtes_Volumen_EUR__c,
                'AC1: an amount change corrects the total.');
        }
        // Korrektur 2: Stage raus aus Won
        System.runAs(rep) {
            Opportunity d = [SELECT StageName FROM Opportunity WHERE Id = :dealId];
            d.StageName = 'Closed Lost';
            // Org-ValRule LossReason_PflichtBeiClosedLost: Verlustgrund Pflicht
            // (Haus-Wert aus CampaignRollupServiceTest). Die Volumen-Korrektur
            // laeuft ueber RahmenvertragVolumeTrigger (Stage-Wanderung), nicht
            // ueber die Followup-IsClosed-Guard-Kette.
            d.Loss_Reason__c = 'ZuTeuer';
            update d;
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(0, v.Erreichtes_Volumen_EUR__c,
                'AC1: a deal that is not won anymore drops out.');
        }
        // Korrektur 3: CloseDate aus dem Term
        System.runAs(rep) {
            Opportunity d = [SELECT StageName, CloseDate FROM Opportunity WHERE Id = :dealId];
            d.StageName = 'Closed Won';
            d.CloseDate = Date.today().addDays(-400); // vor Vertragsbeginn
            update d;
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(0, v.Erreichtes_Volumen_EUR__c,
                'AC1: a won deal outside the term does not count.');
        }
        // Korrektur 4: Löschung
        System.runAs(rep) {
            Opportunity d = [SELECT CloseDate, StageName FROM Opportunity WHERE Id = :dealId];
            d.CloseDate = Date.today();
            update d;
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            delete [SELECT Id FROM Opportunity WHERE Id = :dealId];
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(0, v.Erreichtes_Volumen_EUR__c,
                'AC1: a deleted deal drops out of the total.');
        }
    }

    // ---------- 2: Gruppenumfang + Ausschluss inkl. Teilbaum ----------
    @isTest
    static void groupScopeExclusionIncludesSubtree() {
        User rep = fixtureUser('rep');
        Id parentId = null; Id contractId = null;
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Group Parent');
            insert parent;
            parentId = parent.Id;
            Account sub = new Account(Name = 'V562 Group Sub', ParentId = parent.Id);
            insert sub;
            Account grand = new Account(Name = 'V562 Group Grand', ParentId = sub.Id);
            insert grand;
            Rahmenvertrag__c v = mkContract(parentId, Date.today().addDays(-10),
                                            Date.today().addDays(355), 500000);
            insert v;
            contractId = v.Id;
            insert new Rahmenvertrag_Ausnahme__c(Vertrag__c = v.Id, Account__c = sub.Id);
            // Parent zählt
            insert new Opportunity(Name = 'V562 g-parent', AccountId = parent.Id,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 40000);
            // Sub zählt NICHT (ausgeschlossen)
            insert new Opportunity(Name = 'V562 g-sub', AccountId = sub.Id,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 60000);
            // Enkel zählt NICHT (Teilbaum des ausgeschlossenen Subs)
            insert new Opportunity(Name = 'V562 g-grand', AccountId = grand.Id,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 70000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(40000, v.Erreichtes_Volumen_EUR__c,
                'AC2: parent counts; excluded subsidiary AND its subtree do not.');
        }
    }

    // ---------- 2b: Tochter zählt bei Parent-Vertrag (ohne Ausschluss) ----------
    @isTest
    static void subsidiaryCountsTowardsParentContract() {
        User rep = fixtureUser('rep');
        Id parentId = null; Id contractId = null;
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Sub Parent');
            insert parent;
            parentId = parent.Id;
            Account sub = new Account(Name = 'V562 Sub Child', ParentId = parent.Id);
            insert sub;
            Rahmenvertrag__c v = mkContract(parentId, Date.today().addDays(-10),
                                            Date.today().addDays(355), 500000);
            insert v;
            contractId = v.Id;
            insert new Opportunity(Name = 'V562 sub-deal', AccountId = sub.Id,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 60000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(60000, v.Erreichtes_Volumen_EUR__c,
                'AC2: a subsidiary deal counts towards the parent agreement.');
        }
    }

    // ---------- 9 (ADR-9): abgelaufene Verträge frieren ein ----------
    @isTest
    static void expiredContractFreezes() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Expired');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c v = mkContract(accountId, Date.today().addDays(-400),
                                            Date.today().addDays(-30), 100000);
            insert v;
            contractId = v.Id;
            insert new Opportunity(Name = 'V562 expired-deal', AccountId = accountId,
                                   StageName = 'Closed Won',
                                   CloseDate = Date.today().addDays(-100), Amount = 90000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(0, v.Erreichtes_Volumen_EUR__c,
                'AC/ADR-9: an expired contract is skipped — the 90000 deal must NOT '
                + 'be counted; the field stays at its default 0 (frozen).');
        }
    }

    // ---------- Trigger-Verdrahtung: Deal-Insert enqueued den Recalc ----------
    @isTest
    static void opportunityInsertEnqueuesRecalc() {
        User rep = fixtureUser('rep');
        Id parentId = null; Id contractId = null;
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Trigger');
            insert parent;
            parentId = parent.Id;
            Rahmenvertrag__c v = mkContract(parentId, Date.today().addDays(-10),
                                            Date.today().addDays(355), 200000);
            insert v;
            contractId = v.Id;
        }
        Test.startTest();
        System.runAs(rep) {
            insert new Opportunity(Name = 'V562 trigger-deal', AccountId = parentId,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = 12345);
        }
        Test.stopTest();
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(12345, v.Erreichtes_Volumen_EUR__c,
                'AC1: the Opportunity trigger enqueues the recalc — no manual addition.');
        }
    }

    // ---------- Bulk: 200 Deals in EINEM Insert ----------
    @isTest
    static void bulk200DealsOneInsert() {
        User rep = fixtureUser('rep');
        Id parentId = null; Id contractId = null;
        System.runAs(rep) {
            Account parent = new Account(Name = 'V562 Bulk');
            insert parent;
            parentId = parent.Id;
            Rahmenvertrag__c v = mkContract(parentId, Date.today().addDays(-10),
                                            Date.today().addDays(355), 10000000);
            insert v;
            contractId = v.Id;
            List<Opportunity> seed = new List<Opportunity>();
            for (Integer i = 0; i < 200; i++) {
                seed.add(new Opportunity(Name = 'V562 bulk ' + i, AccountId = parentId,
                                         StageName = 'Closed Won', CloseDate = Date.today(),
                                         Amount = 500));
            }
            // Haus-Befund: separate Insert-Statements = separate Trigger-
            // Aufrufe — seeden mit EINEM Bulk-Insert.
            insert seed;
        }
        Test.startTest();
        Test.stopTest(); // enqueuede Recalc-Jobs laufen hier
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(100000, v.Erreichtes_Volumen_EUR__c,
                'Bulk: 200 x 500 EUR counted in one pass.');
        }
        // Counter-Messung IM Test-Transaktionskontext (Queueable-Jobs laufen
        // in eigenen Transaktionen mit eigenen statischen Zählern):
        // direkter Recalc zählt die Aggregate.
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ parentId });
        System.assertEquals(1, RahmenvertragVolumeService.aggregateSoqlCount,
            'Bulk: exactly ONE aggregate SOQL for the 200-deal contract (not per deal).');
    }

    // ---------- 1d: Delete + Undelete eines Won-Deals — Summe korrigiert
    // sich wieder (AC1: "turns out not to have been a deal after all") ----------
    @isTest
    static void deletedAndUndeletedDealsCorrectTheTotal() {
        User rep = fixtureUser('rep');
        Id accountId = null; Id contractId = null; Id dealId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Vol Del');
            insert a;
            accountId = a.Id;
            Rahmenvertrag__c v = mkContract(accountId, Date.today().addDays(-10),
                                            Date.today().addDays(355), 200000);
            insert v;
            contractId = v.Id;
            Opportunity deal = new Opportunity(Name = 'V562 vol-del', AccountId = accountId,
                StageName = 'Closed Won', CloseDate = Date.today(), Amount = 90000);
            insert deal;
            dealId = deal.Id;
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(90000, v.Erreichtes_Volumen_EUR__c, 'precondition: deal counted.');
        }
        // EIN startTest/stopTest-Paar (Haus-Regel: zweites Paar wirft
        // FinalException — Laufzeit-Befund 707WU00001ceE9D). Beide Jobs
        // (Delete-Enqueue + Undelete-Enqueue) laufen bei stopTest; die
        // Zwischensumme nach dem Delete ist therefore nicht assert-bar —
        // gedeckt sind die Trigger-Zweige after delete + after undelete.
        Test.startTest();
        System.runAs(rep) {
            delete [SELECT Id FROM Opportunity WHERE Id = :dealId];
            Database.undelete([SELECT Id FROM Opportunity WHERE Id = :dealId
                               ALL ROWS]);
        }
        Test.stopTest();
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Erreichtes_Volumen_EUR__c FROM Rahmenvertrag__c
                                  WHERE Id = :contractId];
            System.assertEquals(90000, v.Erreichtes_Volumen_EUR__c,
                'AC1: after delete + undelete the won deal counts again.');
        }
    }
}
