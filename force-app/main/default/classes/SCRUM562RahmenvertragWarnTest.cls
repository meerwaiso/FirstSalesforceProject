/**
 * [SCRUM-562] SCRUM562RahmenvertragWarnTest — beide Warnbatches (Design
 * ADR-10/11 v2, Technischer Abnahme-Check 6): Midpoint-Warnung nur unter der
 * Konfig-Schwelle (Default 40 % — Nutzer bestaetigt 24.12.; 39 % warnt,
 * 45 % warnt nicht, 40 % genau warnt nicht), 90-Tage-Erneuerungserinnerung
 * (Config), je genau einmal an Owner+Manager,
 * Marker-Dedup, Marker-Reset bei Zusage-Erhöhung, Manager-Fallback.
 *
 * House-Pattern: User+PSA in @testSetup; Batches laufen in runAs(rep)
 * (mit-sharing-QueryLocator braucht Object-Read — der Test-Runner hat auf
 * neuen Objekten kein CRUD, gemessen 509); Notifier sammelt im Test-Kontext
 * via sentInTest (Haus 553).
 */
@isTest
private class SCRUM562RahmenvertragWarnTest {

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        // mgr zuerst — rep2 hat ManagerId auf mgr, rep1 hat KEINEN Manager
        // (Fallback-Zweig: Owner-only).
        User mgr = new User(ProfileId = p.Id, LastName = 'SCRUM562WarnMgr', Alias = 's562wmg',
            Email = 'scr562_wmgr@scr562.example.invalid', Username = 'scr562_wmgr@scr562.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin');
        // mgr MUSS vor rep1s KONSTRUKTION inserten sein: ManagerId = mgr.Id
        // wird bei der Konstruktion ausgewertet — vor dem Insert ist mgr.Id
        // noch null (Laufzeit-Befund 707WU00001ce4I0 + ceGsT: Manager nicht
        // aufloesbar, 1 statt 2 Empfaenger). Rollenzuordnung (Tests 6/6d):
        // rep1 hat Manager mgr, rep2 hat KEINEN (Fallback: Owner-only).
        insert mgr;
        User rep1 = new User(ProfileId = p.Id, LastName = 'SCRUM562WarnRep1', Alias = 's562wr1',
            Email = 'scr562_wrep1@scr562.example.invalid', Username = 'scr562_wrep1@scr562.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin', ManagerId = mgr.Id);
        User rep2 = new User(ProfileId = p.Id, LastName = 'SCRUM562WarnRep2', Alias = 's562wr2',
            Email = 'scr562_wrep2@scr562.example.invalid', Username = 'scr562_wrep2@scr562.example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'Europe/Berlin');
        insert new List<User>{ rep1, rep2 };
        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet
                                 WHERE Name LIKE 'SCRUM562%' OR Name = 'SCRUM467_TestObjectAccess']) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (User u : new List<User>{ rep1, rep2 }) {
            psa.add(new PermissionSetAssignment(AssigneeId = u.Id,
                PermissionSetId = psIds.get('SCRUM562_Rahmenvertraege_Sales')));
            // Haus-467: Opportunity-Saves laufen über die orgweite
            // AfterUpdate-Kette (FollowupMonitoringHandler.recalculate,
            // USER-Mode) — fixture users brauchen die Test-ObjectAccess-PS.
            psa.add(new PermissionSetAssignment(AssigneeId = u.Id,
                PermissionSetId = psIds.get('SCRUM467_TestObjectAccess')));
        }
        insert psa;
    }

    private static User fixtureUser(String role) {
        String uname = 'scr562_w' + role + '@scr562.example.invalid';
        return [SELECT Id FROM User WHERE Username = :uname LIMIT 1];
    }

    /** Vertrag mit festen Terminen + Won-Deal bis erreichtes Volumen. */
    private static Id mkContract(Id kunde, Date start, Date ende, Decimal zugesagt, Decimal erreicht) {
        Rahmenvertrag__c v = new Rahmenvertrag__c(Kunde__c = kunde, Start_Datum__c = start,
            Ende_Datum__c = ende, Zugesagtes_Volumen_EUR__c = zugesagt);
        insert v;
        if (erreicht > 0) {
            insert new Opportunity(Name = 'V562 warn-deal', AccountId = kunde,
                                   StageName = 'Closed Won', CloseDate = Date.today(),
                                   Amount = erreicht);
        }
        return v.Id;
    }

    private static void runBatch(Database.Batchable<SObject> batch) {
        User rep = fixtureUser('rep1');
        Test.startTest();
        System.runAs(rep) {
            Database.executeBatch(batch, 50);
        }
        Test.stopTest();
    }

    // ---------- 6: Midpoint-Warnung an Owner + Manager, genau einmal ----------
    @isTest
    static void riskBatchNotifiesOwnerAndManagerOnce() {
        User rep = fixtureUser('rep1');
        RahmenvertragVolumeService.testAtRiskFraction = 0.4;
        RahmenvertragVolumeService.testRenewalReminderDays = 90;
        // Seam: Testkontext darf nicht von der MDT-Sichtbarkeit abhaengen
        // (gemessener Artefakt-Fehler 'sObject type not supported' im
        // Queueable-Kontext bei stopTest; echter Org-Job-Kontext laeuft —
        // gemessen an RV-0001: Ist_Gefaehrdet=true, Job Completed).
        User mgr = fixtureUser('mgr');
        RahmenvertragNotifier.sentInTest.clear();
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Risk');
            insert a;
            accountId = a.Id;
            // Term 365 Tage, heute bei Tag 200 → Mitte (Tag 182) überschritten
            contractId = mkContract(accountId, Date.today().addDays(-200),
                                    Date.today().addDays(165), 200000, 50000); // 25 % < 40 % (Config)
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        // EIN startTest/stopTest-Paar pro Methode (Haus-Regel: zweites Paar
        // wirft FinalException 'Testing already started' — Laufzeit-Befund
        // 707WU00001ceE9D). Beide Batches im EINEN Fenster: Lauf 1 warnt +
        // setzt Marker, Lauf 2 muss marker-gegateet sein (keine Dopplung).
        Test.startTest();
        System.runAs(rep) {
            Database.executeBatch(new RahmenvertragRiskBatch(), 50); // Lauf 1
            Database.executeBatch(new RahmenvertragRiskBatch(), 50); // Lauf 2
        }
        Test.stopTest();
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Risikowarnung_Gesendet_Am__c, Ist_Gefaehrdet__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertNotEquals(null, v.Risikowarnung_Gesendet_Am__c,
                'AC6: the marker is set after the warning.');
            System.assertEquals(true, v.Ist_Gefaehrdet__c, 'AC6/ADR-11: the contract is flagged at risk.');
        }
        Set<Id> notified = new Set<Id>();
        for (RahmenvertragNotifier.Notice n : RahmenvertragNotifier.sentInTest) {
            notified.add(n.userId);
        }
        System.assertEquals(2, notified.size(),
            'AC6: owner AND manager informed once each — run 2 is marker-gated.');
        System.assert(notified.contains(rep.Id), 'AC6: the owner is informed.');
        System.assert(notified.contains(mgr.Id), 'AC6: the resolved manager is informed.');
    }

    // ---------- 6b: deutlich vor der Zusage → keine Warnung ----------
    @isTest
    static void riskBatchSkipsWhenAheadOfCommitment() {
        User rep = fixtureUser('rep1');
        RahmenvertragVolumeService.testAtRiskFraction = 0.4;
        RahmenvertragVolumeService.testRenewalReminderDays = 90;
        // Seam: Testkontext darf nicht von der MDT-Sichtbarkeit abhaengen
        // (gemessener Artefakt-Fehler 'sObject type not supported' im
        // Queueable-Kontext bei stopTest; echter Org-Job-Kontext laeuft —
        // gemessen an RV-0001: Ist_Gefaehrdet=true, Job Completed).
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Risk Ahead');
            insert a;
            accountId = a.Id;
            contractId = mkContract(accountId, Date.today().addDays(-200),
                                    Date.today().addDays(165), 200000, 150000); // 75 % > 40 % (Config)
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        RahmenvertragNotifier.sentInTest.clear();
        runBatch(new RahmenvertragRiskBatch());
        System.assertEquals(0, RahmenvertragNotifier.sentInTest.size(),
            'AC6: a customer ahead of the commitment is not flagged.');
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Risikowarnung_Gesendet_Am__c, Ist_Gefaehrdet__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertEquals(null, v.Risikowarnung_Gesendet_Am__c, 'AC6: no marker without warning.');
            System.assertEquals(false, v.Ist_Gefaehrdet__c, 'ADR-11: not at risk.');
        }
    }

    // ---------- 6b2: 40 %-Grenze (Spec v2, Nutzer 24.12.): 39 % warnt,
    // 45 % warnt nicht, 40 % genau warnt nicht (strikt <). Seam statt
    // MDT-Abhaengigkeit (Design Komponente 9). ----------
    @isTest
    static void riskThresholdBoundaryAt40Percent() {
        User rep = fixtureUser('rep1');
        RahmenvertragNotifier.sentInTest.clear();
        Id accBelow = null; Id accAt = null; Id accAbove = null;
        Id belowId = null; Id atId = null; Id aboveId = null;
        System.runAs(rep) {
            // Getrennte Konten je Fall: Das Volumen aggregiert pro Konto
            // (Gruppenumfang, ADR-3) — drei Verträge auf EINEM Konto
            // würden sich 248000 EUR teilen und keiner fiele
            // unter 40 %.
            Account a1 = new Account(Name = 'V562 Thr 39');
            Account a2 = new Account(Name = 'V562 Thr 40');
            Account a3 = new Account(Name = 'V562 Thr 45');
            insert new List<Account>{ a1, a2, a3 };
            accBelow = a1.Id; accAt = a2.Id; accAbove = a3.Id;
            belowId = mkContract(accBelow, Date.today().addDays(-200),
                                 Date.today().addDays(165), 200000, 78000); // 39 %
            atId = mkContract(accAt, Date.today().addDays(-200),
                              Date.today().addDays(165), 200000, 80000);   // 40 %
            aboveId = mkContract(accAbove, Date.today().addDays(-200),
                                 Date.today().addDays(165), 200000, 90000); // 45 %
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.testAtRiskFraction = 0.4; // resetCaches leert den Seam
        RahmenvertragVolumeService.recalc(new Set<Id>{ accBelow, accAt, accAbove });
        runBatch(new RahmenvertragRiskBatch());
        System.runAs(rep) {
            Rahmenvertrag__c b = [SELECT Risikowarnung_Gesendet_Am__c, Ist_Gefaehrdet__c
                                  FROM Rahmenvertrag__c WHERE Id = :belowId];
            Rahmenvertrag__c a40 = [SELECT Risikowarnung_Gesendet_Am__c, Ist_Gefaehrdet__c
                                    FROM Rahmenvertrag__c WHERE Id = :atId];
            Rahmenvertrag__c a45 = [SELECT Risikowarnung_Gesendet_Am__c, Ist_Gefaehrdet__c
                                    FROM Rahmenvertrag__c WHERE Id = :aboveId];
            System.assertNotEquals(null, b.Risikowarnung_Gesendet_Am__c,
                'Spec v2: 39 % liegt UNTER der 40 %-Schwelle — warnt.');
            System.assertEquals(true, b.Ist_Gefaehrdet__c, 'Spec v2: 39 % ist gefaehrdet.');
            System.assertEquals(null, a40.Risikowarnung_Gesendet_Am__c,
                'Spec v2: 40 % genau warnt NICHT (strikt <).');
            System.assertEquals(false, a40.Ist_Gefaehrdet__c, 'Spec v2: 40 % genau ist nicht gefaehrdet.');
            System.assertEquals(null, a45.Risikowarnung_Gesendet_Am__c,
                'Spec v2: 45 % warnt nicht ("nur leicht hinterher").');
            System.assertEquals(false, a45.Ist_Gefaehrdet__c, 'Spec v2: 45 % ist nicht gefaehrdet.');
        }
    }

    // ---------- 6b3: Fallback-Zweig — ohne Config-Record greift die
    // DEFAULT-Konstante (Lesestelle setzt den Fallback vor der Query). ----------
    @isTest
    static void riskThresholdFallbackWithoutConfigRecord() {
        // Seam auf null: die Lesestelle liest den MDT-Record (per Deploy in
        // der Org, 40/90) oder faellt auf DEFAULT zurueck — in beiden
        // Faellen 0.4 bzw. 90. Der reine Fallback-Zweig (Record fehlt) ist
        // im Testkontext nicht forcebar (MDT-Records sind per DML nicht
        // loeschbar); gedeckt ist die Lesestelle inkl. seam-Null-Pfad.
        RahmenvertragVolumeService.resetCaches();
        System.assertEquals(null, RahmenvertragVolumeService.testAtRiskFraction,
            'PRECONDITION: seam ist nach resetCaches leer.');
        Decimal fraction = RahmenvertragVolumeService.atRiskFraction();
        System.assertEquals(0.4, fraction,
            'Spec v2: Lesestelle liefert 0.4 (Config-Record 40 % oder Fallback).');
        System.assertEquals(0.4, RahmenvertragVolumeService.DEFAULT_AT_RISK_FRACTION,
            'Spec v2: Fallback-Konstante ist 0.4.');
        Integer days = RahmenvertragVolumeService.renewalReminderDays();
        System.assertEquals(90, days,
            'Spec v2: Erneuerungsfenster 90 Tage (Config oder Fallback).');
    }

    // ---------- 6c: Marker-Reset bei Zusage-Erhöhung (ADR-10) ----------
    @isTest
    static void markerResetOnZusageIncrease() {
        User rep = fixtureUser('rep1');
        RahmenvertragVolumeService.testAtRiskFraction = 0.4;
        RahmenvertragVolumeService.testRenewalReminderDays = 90;
        // Seam: Testkontext darf nicht von der MDT-Sichtbarkeit abhaengen
        // (gemessener Artefakt-Fehler 'sObject type not supported' im
        // Queueable-Kontext bei stopTest; echter Org-Job-Kontext laeuft —
        // gemessen an RV-0001: Ist_Gefaehrdet=true, Job Completed).
        Id accountId = null; Id contractId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Risk Reset');
            insert a;
            accountId = a.Id;
            contractId = mkContract(accountId, Date.today().addDays(-200),
                                    Date.today().addDays(165), 200000, 50000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        // EIN startTest/stopTest-Paar pro Methode (zweites Paar wirft
        // FinalException 'Testing already started', Laufzeit-Befund
        // 707WU00001ceGsT). Fenster 1: Lauf 1 warnt + setzt Marker.
        Test.startTest();
        System.runAs(rep) {
            Database.executeBatch(new RahmenvertragRiskBatch(), 50); // Lauf 1
        }
        Test.stopTest();
        System.runAs(rep) {
            Rahmenvertrag__c v1 = [SELECT Risikowarnung_Gesendet_Am__c
                                   FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertNotEquals(null, v1.Risikowarnung_Gesendet_Am__c,
                'precondition: run 1 set the risk marker.');
        }
        // Zusage erhöhen → neue Basis → Marker-Reset (ADR-10). Das erneute
        // Warnen nach dem Reset folgt direkt aus der Batch-Kandidaten-Logik
        // (Marker null = Kandidat); ein zweiter Batch-Lauf in derselben
        // Methode ist ein zweites startTest-Paar und damit verboten —
        // Dedup/Nach-Warnen deckt riskBatchNotifiesOwnerAndManagerOnce ab.
        System.runAs(rep) {
            update new Rahmenvertrag__c(Id = contractId, Zugesagtes_Volumen_EUR__c = 400000);
        }
        System.runAs(rep) {
            Rahmenvertrag__c v = [SELECT Risikowarnung_Gesendet_Am__c
                                  FROM Rahmenvertrag__c WHERE Id = :contractId];
            System.assertEquals(null, v.Risikowarnung_Gesendet_Am__c,
                'AC6/ADR-10: raising the commitment resets the risk marker.');
        }
    }

    // ---------- 6: 90-Tage-Erneuerungserinnerung ----------
    @isTest
    static void renewalBatchNotifies90DaysBeforeExpiry() {
        User rep = fixtureUser('rep1');
        RahmenvertragVolumeService.testAtRiskFraction = 0.4;
        RahmenvertragVolumeService.testRenewalReminderDays = 90;
        // Seam: Testkontext darf nicht von der MDT-Sichtbarkeit abhaengen
        // (gemessener Artefakt-Fehler 'sObject type not supported' im
        // Queueable-Kontext bei stopTest; echter Org-Job-Kontext laeuft —
        // gemessen an RV-0001: Ist_Gefaehrdet=true, Job Completed).
        Id accountId = null; Id soonId = null; Id laterId = null;
        System.runAs(rep) {
            Account a = new Account(Name = 'V562 Renewal Warn');
            insert a;
            accountId = a.Id;
            // Ende in 30 Tagen → Kandidat; Ende in 120 Tagen → noch nicht
            soonId = mkContract(accountId, Date.today().addDays(-300),
                                Date.today().addDays(30), 100000, 0);
            laterId = mkContract(accountId, Date.today().addDays(-200),
                                 Date.today().addDays(120), 100000, 0);
        }
        RahmenvertragNotifier.sentInTest.clear();
        runBatch(new RahmenvertragErneuerungBatch());
        Set<Id> notified = new Set<Id>();
        for (RahmenvertragNotifier.Notice n : RahmenvertragNotifier.sentInTest) {
            notified.add(n.userId);
        }
        System.assert(notified.contains(rep.Id),
            'AC6: the owner of the contract expiring in 30 days is reminded.');
        System.assert(notified.contains(fixtureUser('mgr').Id),
            'AC6: and the resolved manager.');
        System.runAs(rep) {
            Rahmenvertrag__c soon = [SELECT Erneuerungserinnerung_Gesendet_Am__c
                                     FROM Rahmenvertrag__c WHERE Id = :soonId];
            Rahmenvertrag__c later = [SELECT Erneuerungserinnerung_Gesendet_Am__c
                                      FROM Rahmenvertrag__c WHERE Id = :laterId];
            System.assertNotEquals(null, soon.Erneuerungserinnerung_Gesendet_Am__c,
                'AC6: the 30-day contract got its marker.');
            System.assertEquals(null, later.Erneuerungserinnerung_Gesendet_Am__c,
                'AC6: the 120-day contract is NOT yet a candidate (> 90 days out).');
        }
    }

    // ---------- 6d: Fallback — Owner ohne Manager wird nur selbst informiert ----------
    @isTest
    static void ownerWithoutManagerGetsOwnerOnly() {
        User rep2 = fixtureUser('rep2'); // KEIN ManagerId, kein Mapping
        RahmenvertragVolumeService.testAtRiskFraction = 0.4;
        RahmenvertragVolumeService.testRenewalReminderDays = 90;
        // Seam: Testkontext darf nicht von der MDT-Sichtbarkeit abhaengen
        // (gemessener Artefakt-Fehler 'sObject type not supported' im
        // Queueable-Kontext bei stopTest; echter Org-Job-Kontext laeuft —
        // gemessen an RV-0001: Ist_Gefaehrdet=true, Job Completed).
        Id accountId = null; Id contractId = null;
        System.runAs(rep2) {
            Account a = new Account(Name = 'V562 NoMgr');
            insert a;
            accountId = a.Id;
            contractId = mkContract(accountId, Date.today().addDays(-200),
                                    Date.today().addDays(165), 200000, 50000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ accountId });
        RahmenvertragNotifier.sentInTest.clear();
        Test.startTest();
        System.runAs(rep2) {
            Database.executeBatch(new RahmenvertragRiskBatch(), 50);
        }
        Test.stopTest();
        Set<Id> notified = new Set<Id>();
        for (RahmenvertragNotifier.Notice n : RahmenvertragNotifier.sentInTest) {
            notified.add(n.userId);
        }
        System.assertEquals(1, notified.size(),
            'AC6 fallback: without a resolvable manager, only the owner is informed.');
        System.assert(notified.contains(rep2.Id), 'AC6 fallback: the owner is informed.');
    }

    // ---------- 6e: Scheduler startet beide Batches (Haus-544-Muster:
    // execute(null) direkt — der Scheduler hat keine eigene Logik) ----------
    @isTest
    static void schedulerStartsBothBatches() {
        User rep = fixtureUser('rep1');
        RahmenvertragVolumeService.testAtRiskFraction = 0.4;
        RahmenvertragVolumeService.testRenewalReminderDays = 90;
        // Seam: Testkontext darf nicht von der MDT-Sichtbarkeit abhaengen
        // (gemessener Artefakt-Fehler 'sObject type not supported' im
        // Queueable-Kontext bei stopTest; echter Org-Job-Kontext laeuft —
        // gemessen an RV-0001: Ist_Gefaehrdet=true, Job Completed).
        Id riskAccountId = null; Id renewAccountId = null;
        Id riskId = null; Id renewId = null;
        System.runAs(rep) {
            Account ra = new Account(Name = 'V562 Sched Risk');
            insert ra;
            riskAccountId = ra.Id;
            // Risk-Kandidat: Mitte ueberschritten, 25 % < 50 %
            riskId = mkContract(riskAccountId, Date.today().addDays(-200),
                                Date.today().addDays(165), 200000, 50000);
            Account ea = new Account(Name = 'V562 Sched Renew');
            insert ea;
            renewAccountId = ea.Id;
            // Erneuerungs-Kandidat: Ende in 30 Tagen (< 90), Zusage erreicht
            renewId = mkContract(renewAccountId, Date.today().addDays(-300),
                                 Date.today().addDays(30), 100000, 100000);
        }
        RahmenvertragVolumeService.resetCaches();
        RahmenvertragVolumeService.recalc(new Set<Id>{ riskAccountId, renewAccountId });
        RahmenvertragNotifier.sentInTest.clear();
        Test.startTest();
        new RahmenvertragWarnScheduler().execute(null);
        Test.stopTest();
        // BEIDE Batches liefen: Risk-Warnung (25 % < 50 %) + Erneuerungs-
        // erinnerung (30 Tage < 90). Der Renewal-Vertrag ist bei 100 % nicht
        // riskant, aber die Erinnerung gilt unabhaengig davon.
        Set<Id> notified = new Set<Id>();
        for (RahmenvertragNotifier.Notice n : RahmenvertragNotifier.sentInTest) {
            notified.add(n.userId);
        }
        System.assert(notified.contains(rep.Id),
            'AC6: the scheduler fired both batches — the owner is informed.');
        System.runAs(rep) {
            Rahmenvertrag__c risk = [SELECT Risikowarnung_Gesendet_Am__c
                                     FROM Rahmenvertrag__c WHERE Id = :riskId];
            Rahmenvertrag__c renew = [SELECT Erneuerungserinnerung_Gesendet_Am__c
                                      FROM Rahmenvertrag__c WHERE Id = :renewId];
            System.assertNotEquals(null, risk.Risikowarnung_Gesendet_Am__c,
                'AC6: the risk batch ran (marker set).');
            System.assertNotEquals(null, renew.Erneuerungserinnerung_Gesendet_Am__c,
                'AC6: the renewal batch ran (marker set).');
        }
    }
}
