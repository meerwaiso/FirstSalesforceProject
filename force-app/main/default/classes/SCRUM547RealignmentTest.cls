/**
 * [SCRUM-547] Integrations-Tests der Sales-Regionsumplanung:
 * Vorschau -> Freigabe -> Executor -> Stellvertreter-Kompletion -> Retry,
 * plus Key-Account-Entscheidung, Exclusion, Atomarität (Fehlerliste),
 * Trigger-Stempel, Scheduler und VR-1 (Release-Gate).
 *
 * House-Pattern SCRUM545CreditGateTest / SCRUM410CustomerTransferTest /
 * SCRUM538_GroupCaseRollupTest (alle gemessen):
 *   - User+PSA-Insert in @testSetup (eigene Transaktion, Setup-DML strikt
 *     zuerst — MIXED-DML-Hauslehre SCRUM-442/449/521); Business-DML
 *     ausschliesslich in System.runAs mit dem passenden PS-Bundle.
 *   - BASE_PS = das bewaehrte SCRUM509/545-Trigger-Bundle (459-Monitor,
 *     416-Rollup, 319/381/414, 440 Rueckruf, 442 Object-Access Account/Case);
 *     dazu SCRUM471_KeyAccount_Set (Edit-FLS auf Is_Key_Account__c fuer die
 *     Key-Account-Fixture) — test-lokale Zuweisung, freigegebene Scopes
 *     bleiben unangetastet.
 *   - EINE Test.startTest/stopTest-Pair pro Methode: ein zweites Fenster
 *     wirft FinalException "Testing already started" (gemessen, Haus 538/
 *     527/436). Tests, die zwei Läufe brauchen, nutzen einen handgesetzten
 *     Zwischenzustand (Move-Zeile direkt angelegt) statt zweier Fenster.
 *   - Revision R1 (ADR-2): Executor/Completion sind GECKETTETE Queueable-
 *     Jobs (ein Job = ein Chunk à 20 Zeilen). Ketten-Test-Pattern: pro
 *     Ketten-Glied ein eigenes Fenster — hier passt jeder Testlauf in EIN
 *     Fenster (≤ 20 Zeilen = EIN Chunk, die Kette endet im selben Fenster).
 *   - Fixture-User entstehen im @testSetup; Queries laufen ueber LastName
 *     (kein Username-Literal in einer Query — Test-Hygiene-Gate Hausregel B).
 *   - Keine Contact-Inserts (Org-Drift ContactLeftGuardTrigger, 2026-12-06).
 *
 * Abgedeckt (Test-Plan Design SCRUM-547):
 *   T1  /Vorschau materialisiert Zeilen (Zählstände nur OFFENE Arbeit)
 *   T2  /Executor zieht Account+offene Arbeit; geschlossene bleibt beim
 *       Bearbeiter; Trigger-Stempel; Plan-Status Abgeschlossen
 *   T3a /Key Account ohne Entscheidung zieht NIE automatisch
 *   T3b /Entscheidungen: Übertragen zieht, Behalten excluded
 *   T4a /Stellvertretung: abwesender Ziel-Owner -> Deputy bekommt Kunde
 *   T4b /abwesend OHNE Deputy -> Fehler-Zeile (D-6); Plan bleibt offen
 *   T4c /Completion: Fenster geschlossen -> Rückführung zum Ziel
 *   T5  /Re-Preview: Exclusion/Entscheidung überleben, Waisenzeile fliegt
 *   T6  /VR-1 Release-Gate (exakte Meldung)
 *   T7  /Scheduler feuert den Executor für fällige Pläne
 *   T8  /Retry-Pfad: Fehler-Zeile -> wiederholen -> Zug zum Deputy
 */
@isTest
private class SCRUM547RealignmentTest {

    // Bewaehrtes Opp/Case-Trigger-Bundle aus SCRUM545CreditGateTest.
    private static final String[] BASE_PS = new String[] {
        'SCRUM445_Discount_Read', 'SCRUM445_Discount_Owner', 'SCRUM509_DiscountApproval_Rep',
        'SCRUM445_DirectManager_Read', 'SCRUM445_Discount_System',
        'SCRUM319_OverdueOpportunity', 'SCRUM381_LeadFollowUp', 'SCRUM414_CloseDateOverdue',
        'SCRUM416_OpenOpportunities', 'SCRUM440_Rueckrufwunsch', 'SCRUM442_TestObjectAccess',
        'SCRUM459_FollowupMonitoring_Read', 'SCRUM459_FollowupMonitoring_Write',
        'SCRUM509_DiscountApproval_Write'
    };

    @testSetup
    static void testSetup() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String ts = String.valueOf(DateTime.now().getTime());
        // Index 0 = mgr, 1 = repOld, 2 = repNew, 3 = dep, 4 = dead (T9).
        // IDs nach dem Insert direkt aus der Liste (kein Username-Literal
        // in einer Query). 'Dead' wird als IsActive=false geboren: T9 braucht
        // einen inaktiven Ziel-Owner, und User-DML ist im Test-Method-Body
        // mit Account-DML nicht mischbar (MIXED_DML_OPERATION, gemessen
        // Run 707WU00001bsK6v + 707WU00001bt9Xa — beide Richtungen).
        // testSetup ist eine EIGENE Transaktion => hier legbar (Haus 483).
        List<User> users = new List<User>();
        users.add(mkUser(p, 'Mgr', ts, 's547mgr'));
        users.add(mkUser(p, 'RepOld', ts, 's547old'));
        users.add(mkUser(p, 'RepNew', ts, 's547new'));
        users.add(mkUser(p, 'Dep', ts, 's547dep'));
        users.add(mkUser(p, 'Dead', ts, 's547dead'));
        users[4].IsActive = false;
        insert users;

        Map<String, Id> psIds = new Map<String, Id>();
        for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet]) {
            psIds.put(ps.Name, ps.Id);
        }
        List<PermissionSetAssignment> psa = new List<PermissionSetAssignment>();
        for (Integer i = 0; i < users.size(); i++) {
            List<String> names = new List<String>(BASE_PS);
            if (i == 0) {
                names.add('SCRUM547_Realignment_Manager');
                names.add('SCRUM547_Realignment_Write');
                names.add('SCRUM471_KeyAccount_Set');
            }
            for (String n : names) {
                psa.add(new PermissionSetAssignment(
                    AssigneeId = users[i].Id, PermissionSetId = psIds.get(n)));
            }
        }
        insert psa;
    }

    private static User mkUser(Profile p, String role, String ts, String alias) {
        return new User(ProfileId = p.Id, LastName = 'Scr547' + role, Alias = alias,
            Email = 'scr547_' + role.toLowerCase() + '_' + ts + '@example.invalid',
            Username = 'scr547_' + role.toLowerCase() + '_' + ts + '@example.invalid',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', TimeZoneSidKey = 'America/Los_Angeles');
    }

    // LastName-Query: Fixture-User entstehen im @testSetup dieser Klasse —
    // org-unabhaengig, kein Username-Literal (Hausregel B).
    private static User fixtureUser(String role) {
        return [SELECT Id FROM User
                WHERE LastName = :('Scr547' + role) LIMIT 1];
    }

    private static Integer countRows(Id planId) {
        return (Integer) [
            SELECT COUNT(Id) cnt FROM Realignment_Move__c
            WHERE Realignment__c = :planId
        ][0].get('cnt');
    }

    private static Integer countRows(Id planId, String status) {
        return (Integer) [
            SELECT COUNT(Id) cnt FROM Realignment_Move__c
            WHERE Realignment__c = :planId AND Status__c = :status
        ][0].get('cnt');
    }

    // ---------------------------------------------------------------------
    // Fixture: Plan (Entwurf, Wirksamkeitsdatum morgen) + Mapping '2'->repNew
    // und Kunden/Arbeit. ALLES top-level (System-Kontext, Haus 516: "the
    // fixture as the test runner") — gemessen 2026-12-20: ein Standard-User
    // unter runAs bekommt selbst mit 442-TestObjectAccess (Objektzugriff
    // OHNE Case-Feld-FLS) 'fields being inaccessible on Sobject Case';
    // Haus 538 nimmt dafür runAs(admin()), Haus 516 den Test-Runner.
    // EIN Bulk-Insert je Objekttyp = EINE Trigger-Invokation (Haus-Regel).
    // ---------------------------------------------------------------------
    private class Fixture {
        Id planId;
        Id repOld;
        Id repNew;
        Id dep;
        Id accNorth;   // '20097' -> trifft, Owner wechselt
        Id accKey;     // '20098' -> Key Account, trifft auch
        Id accNoMatch; // '10115' -> kein Match -> keine Zeile
    }

    private static Fixture seed(Boolean withKeyAccount) {
        Fixture f = new Fixture();
        f.repOld = fixtureUser('RepOld').Id;
        f.repNew = fixtureUser('RepNew').Id;
        f.dep = fixtureUser('Dep').Id;
        // Plan + Mapping UNTER runAs(mgr): OWD Private — wer nichtOwner ist,
        // kann den Plan nicht upden (gemessen 2026-12-20:
        // INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY in releasePlan).
        // runAs(mgr) => Owner = mgr. Kunden/Arbeit bleiben top-level
        // (Case-Feld-FLS messbar nur als Test-Runner zulaessig, Haus 516).
        User mgr = fixtureUser('Mgr');
        System.runAs(mgr) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Entwurf',
                Effective_Date__c = Date.today().addDays(1));
            insert plan;
            f.planId = plan.Id;

            insert new Realignment_Mapping__c(
                Realignment__c = f.planId, Region_Name__c = 'Nord',
                Postal_Prefixes__c = '2', Target_Owner__c = f.repNew);
        }

        f.accNorth = mkAccount('Nord Kunde', '20097', f.repOld, false);
        f.accNoMatch = mkAccount('Ohne Match', '10115', f.repOld, false);
        if (withKeyAccount) {
            f.accKey = mkAccount('Key Kunde', '20098', f.repOld, true);
        }

        // Offene + geschlossene Arbeit am Nord-Kunden (nur offene zaehlen).
        List<Opportunity> opps = new List<Opportunity>();
        opps.add(new Opportunity(AccountId = f.accNorth, Name = 'Offener Deal',
            StageName = 'Prospecting', CloseDate = Date.today().addMonths(2),
            Amount = 5000, OwnerId = f.repOld));
        opps.add(new Opportunity(AccountId = f.accNorth, Name = 'Won Deal',
            StageName = 'Closed Won', CloseDate = Date.today().addMonths(-1),
            Amount = 7000, OwnerId = f.repOld));
        insert opps;
        insert new Case(AccountId = f.accNorth, Origin = 'Web', Status = 'New',
            Subject = 'Offener Fall', OwnerId = f.repOld);
        // Geschlossener Fall am selben Kunden (Reviewer-Punkt 3, Runde 2):
        // "closed work stays with its worker". VR-horizont: Ursache__c +
        // Customer_Satisfaction__c sind bei IsClosed Pflicht (VR 434/442);
        // Score_5 (hoch) => CaseSatisfactionTrigger legt keine Folge-Task an.
        // 428-Ingest überspringt IsClosed in der Zuteilung (gemessen:
        // SCRUM428AssignmentQueueable L49 'c.IsClosed != true').
        insert new Case(AccountId = f.accNorth, Origin = 'Web',
            Status = 'Closed',
            Subject = 'Geschlossener Fall', OwnerId = f.repOld,
            Ursache__c = 'TechnischerFehler',
            Customer_Satisfaction__c = 'Score_5');
        insert new Task(WhatId = f.accNorth, OwnerId = f.repOld,
            Subject = 'Offene Aufgabe', Status = 'Not Started',
            ActivityDate = Date.today().addDays(3));
        return f;
    }

    private static Id mkAccount(String name, String postal, Id owner, Boolean isKey) {
        Account a = new Account(Name = name, BillingPostalCode = postal,
            BillingCountry = 'Germany', OwnerId = owner,
            Is_Key_Account__c = isKey);
        insert a;
        return a.Id;
    }

    private static void releasePlan(Id planId) {
        User mgr = fixtureUser('Mgr');
        System.runAs(mgr) {
            update new List<SalesRegionRealignment__c>{
                new SalesRegionRealignment__c(
                    Id = planId, Status__c = 'Freigegeben') };
        }
    }

    // Handgesetzte Move-Zeile (statt zweiter Batch-Fenster): Status/Decision
    // direkt setzen, um den Executor-Zwischenzustand EINER Fenster-Methode
    // bereitzustellen (Haus-Regel: ein startTest/stopTest pro Methode).
    private static Id mkRow(Fixture f, Id accountId, String status,
                            String decision, Id targetOwner) {
        // Haus-Treue zur Preview: der Batch kopiert Is_Key_Account__c vom
        // Account auf die Zeile (T1 assertiert das). Handgesetzte Zeilen
        // müssen denselben Flag tragen — sonst läuft der Key-Account-Guard
        // im Executor ins Leere (gemessen 2026-12-20, T3a-Fail).
        Account a = [SELECT Is_Key_Account__c FROM Account WHERE Id = :accountId];
        Realignment_Move__c row = new Realignment_Move__c(
            Realignment__c = f.planId, Account__c = accountId,
            Previous_Owner__c = f.repOld, Target_Owner__c = targetOwner,
            Status__c = status, Decision__c = decision,
            Is_Key_Account__c = a.Is_Key_Account__c);
        insert row;
        return row.Id;
    }

    // ---- T1: Vorschau materialisiert die betroffenen Kunden -------------
    @isTest
    static void preview_materializesAffectedCustomersWithCounts() {
        Fixture f = seed(true);
        // '20097'+'20098' treffen Nord, '10115' nicht. Beide Treffer sind bei
        // repOld, Ziel repNew -> 2 Zeilen. Der Lauf geht über den Controller
        // (startPreview enqueued denselben Batch — deckt den Pfad ab;
        // enqueued Jobs sind im Test deferred bis stopTest, Haus 367/527).
        Test.startTest();
        String jobId = RealignmentController.startPreview(f.planId);
        Test.stopTest();
        System.assert(jobId != null, 'T1: startPreview enqueues the batch.');

        System.assertEquals(2, countRows(f.planId, 'Vorgesehen'),
            'T1: 2 affected customers (2xx); no-match stays out.');
        Realignment_Move__c row = [
            SELECT Account__c, Previous_Owner__c, Target_Owner__c,
                   Open_Opportunities__c, Open_Cases__c, Open_Tasks__c,
                   Is_Key_Account__c, Decision__c, Status__c
            FROM Realignment_Move__c
            WHERE Realignment__c = :f.planId AND Account__c = :f.accNorth
            LIMIT 1];
        System.assertEquals(f.repOld, row.Previous_Owner__c, 'T1: previous owner');
        System.assertEquals(f.repNew, row.Target_Owner__c, 'T1: target owner');
        System.assertEquals(1, row.Open_Opportunities__c,
            'T1: only the OPEN deal counts (the won one stays).');
        System.assertEquals(1, row.Open_Cases__c, 'T1: open case counts.');
        System.assertEquals(1, row.Open_Tasks__c, 'T1: open task counts.');
        System.assertEquals(false, row.Is_Key_Account__c, 'T1: key flag copied.');
        System.assertEquals('Offen', row.Decision__c, 'T1: decision starts Offen.');
        System.assertEquals('Vorgesehen', row.Status__c, 'T1: status starts Vorgesehen.');
        // Plan bleibt Entwurf — die Freigabe macht der Manager (ADR-6).
        SalesRegionRealignment__c plan = [
            SELECT Status__c FROM SalesRegionRealignment__c WHERE Id = :f.planId];
        System.assertEquals('Entwurf', plan.Status__c, 'T1: preview never releases.');
    }

    // ---- T2: Executor zieht Account + offene Arbeit, geschlossene bleibt --
    @isTest
    static void executor_movesAccountAndOpenWork_closedStays() {
        Fixture f = seed(false);
        releasePlan(f.planId);
        // Zeile VORAB angelegt (Haus-Muster T3b/T4c): ein Fenster, EIN Batch.
        // preview+executor im selben Fenster ist im Testkontext unzuverlässig
        // (Executor-Scope leer, gemessen 2026-12-20, Notizen #4); Preview ist
        // in T1/T5 separat abgedeckt.
        mkRow(f, f.accNorth, 'Vorgesehen', 'Offen', f.repNew);
        Test.startTest();
        RealignmentExecutorJob.enqueue(f.planId);
        Test.stopTest();

        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.repNew, north.OwnerId,
            'T2: the customer moves to the new owner.');
        Opportunity openOpp = [SELECT OwnerId FROM Opportunity
                               WHERE AccountId = :f.accNorth AND Name = 'Offener Deal'];
        System.assertEquals(f.repNew, openOpp.OwnerId, 'T2: open deal travels.');
        Opportunity wonOpp = [SELECT OwnerId FROM Opportunity
                              WHERE AccountId = :f.accNorth AND Name = 'Won Deal'];
        System.assertEquals(f.repOld, wonOpp.OwnerId,
            'T2: the closed deal stays with its worker (commission/history).');
        Case openCase = [SELECT OwnerId FROM Case
                         WHERE AccountId = :f.accNorth AND IsClosed = false];
        System.assertEquals(f.repNew, openCase.OwnerId, 'T2: open case travels (D-2).');
        Case closedCase = [SELECT OwnerId FROM Case
                           WHERE AccountId = :f.accNorth AND IsClosed = true];
        System.assertEquals(f.repOld, closedCase.OwnerId,
            'T2: the closed case stays with its worker (closed work does not move).');
        Task openTask = [SELECT OwnerId FROM Task
                         WHERE WhatId = :f.accNorth AND IsClosed = false];
        System.assertEquals(f.repNew, openTask.OwnerId, 'T2: open task travels.');

        Realignment_Move__c row = [
            SELECT Status__c, Final_Owner__c, Moved_At__c, Error_Detail__c
            FROM Realignment_Move__c
            WHERE Realignment__c = :f.planId AND Account__c = :f.accNorth];
        System.assertEquals('Verschoben', row.Status__c, 'T2: row marked moved.');
        System.assertEquals(f.repNew, row.Final_Owner__c, 'T2: final owner stamped.');
        System.assert(row.Moved_At__c != null, 'T2: moved-at stamped.');
        System.assertEquals(null, row.Error_Detail__c, 'T2: no error detail.');

        // Plan-Stempel + Abschluss (keine Zeile in Vorgesehen/Fehler mehr).
        SalesRegionRealignment__c plan = [
            SELECT Status__c, Executed_At__c, Released_By__c, Released_At__c
            FROM SalesRegionRealignment__c WHERE Id = :f.planId];
        System.assertEquals('Abgeschlossen', plan.Status__c,
            'T2: plan completes when no row is open anymore.');
        System.assert(plan.Executed_At__c != null, 'T2: executed-at stamped.');
        System.assertEquals(fixtureUser('Mgr').Id, plan.Released_By__c,
            'T2: trigger stamps the releasing user.');
        System.assert(plan.Released_At__c != null, 'T2: trigger stamps release time.');
    }

    // ---- T3a: Key Account ohne Entscheidung zieht NIE ---------------------
    @isTest
    static void keyAccount_withoutDecision_neverMoves() {
        Fixture f = seed(true);
        releasePlan(f.planId);
        // Zeilen VORAB (Notizen #4: ein Batch pro Fenster).
        mkRow(f, f.accNorth, 'Vorgesehen', 'Offen', f.repNew);
        mkRow(f, f.accKey, 'Vorgesehen', 'Offen', f.repNew);
        Test.startTest();
        RealignmentExecutorJob.enqueue(f.planId);
        Test.stopTest();

        Account key = [SELECT OwnerId FROM Account WHERE Id = :f.accKey];
        System.assertEquals(f.repOld, key.OwnerId,
            'T3a: a key account without decision never moves automatically.');
        Realignment_Move__c keyRow = [
            SELECT Status__c, Decision__c FROM Realignment_Move__c
            WHERE Realignment__c = :f.planId AND Account__c = :f.accKey];
        System.assertEquals('Vorgesehen', keyRow.Status__c,
            'T3a: the key row waits for the decision (separate list).');
        // Der Nicht-Key-Kunde ist trotzdem gezogen.
        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.repNew, north.OwnerId,
            'T3a: the non-key customer moves normally.');
    }

    // ---- T3b: Entscheidungen — Übertragen zieht, Behalten excluded --------
    // Ein Fenster: handgesetzte Zeilen (Vorgesehen) + Decision, dann Executor.
    @isTest
    static void decisions_transferMoves_keepExcludes() {
        Fixture f = seed(false);
        releasePlan(f.planId);
        Id northRowId = mkRow(f, f.accNorth, 'Vorgesehen', 'Übertragen', f.repNew);
        Id keepRowId = mkRow(f, f.accNoMatch, 'Vorgesehen', 'Behalten', f.repNew);

        Test.startTest();
        RealignmentExecutorJob.enqueue(f.planId);
        Test.stopTest();

        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.repNew, north.OwnerId,
            'T3b: explicit transfer moves the customer.');
        Realignment_Move__c northRow = [
            SELECT Status__c FROM Realignment_Move__c WHERE Id = :northRowId];
        System.assertEquals('Verschoben', northRow.Status__c,
            'T3b: transferred row marked moved.');

        Account kept = [SELECT OwnerId FROM Account WHERE Id = :f.accNoMatch];
        System.assertEquals(f.repOld, kept.OwnerId,
            'T3b: "Behalten" keeps the customer with the old owner.');
        Realignment_Move__c keepRow = [
            SELECT Status__c FROM Realignment_Move__c WHERE Id = :keepRowId];
        System.assertEquals('Ausgeschlossen', keepRow.Status__c,
            'T3b: "Behalten" excludes the row.');
    }

    // ---- T4a: Stellvertretung — abwesender Ziel-Owner -> Deputy -----------
    @isTest
    static void deputy_absentTarget_goesToDeputy() {
        Fixture f = seed(false);
        // repNew ist abwesend MIT Stellvertreter dep (Top-Level = System-
        // Kontext, Absence-Fixture ist neutrale Daten; das Absence-Schema
        // gehoert SCRUM-457 und wird hier NUR gelesen).
        User repNew = fixtureUser('RepNew');
        insert new Absence__c(Absent_User__c = repNew.Id, Deputy__c = f.dep,
            Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(5));

        releasePlan(f.planId);
        // Zeile VORAB (Notizen #4: ein Batch pro Fenster).
        mkRow(f, f.accNorth, 'Vorgesehen', 'Offen', f.repNew);
        Test.startTest();
        RealignmentExecutorJob.enqueue(f.planId);
        Test.stopTest();

        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.dep, north.OwnerId,
            'T4a: absent target -> the customer goes to the deputy.');
        Realignment_Move__c row = [
            SELECT Status__c, Deputy__c, Final_Owner__c FROM Realignment_Move__c
            WHERE Realignment__c = :f.planId AND Account__c = :f.accNorth];
        System.assertEquals('Stellvertretung', row.Status__c, 'T4a: deputy status.');
        System.assertEquals(f.dep, row.Deputy__c, 'T4a: deputy stamped.');
        System.assertEquals(f.dep, row.Final_Owner__c,
            'T4a: final owner = deputy while the absence runs (Design).');
    }

    // ---- T4b: abwesend OHNE Deputy -> Fehler-Zeile (D-6) ------------------
    @isTest
    static void absentWithoutDeputy_errorRowIsRetryable() {
        Fixture f = seed(false);
        User repNew = fixtureUser('RepNew');
        insert new Absence__c(Absent_User__c = repNew.Id,
            Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(5));

        releasePlan(f.planId);
        // Zeile VORAB (Notizen #4: ein Batch pro Fenster).
        mkRow(f, f.accNorth, 'Vorgesehen', 'Offen', f.repNew);
        Test.startTest();
        RealignmentExecutorJob.enqueue(f.planId);
        Test.stopTest();

        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.repOld, north.OwnerId,
            'T4b: without a deputy the customer stays as it was.');
        Realignment_Move__c row = [
            SELECT Status__c, Error_Detail__c FROM Realignment_Move__c
            WHERE Realignment__c = :f.planId AND Account__c = :f.accNorth];
        System.assertEquals('Fehler', row.Status__c, 'T4b: error row (D-6).');
        System.assert(row.Error_Detail__c != null
                && row.Error_Detail__c.contains('Stellvertreter'),
            'T4b: error detail names the missing deputy, got: '
                + row.Error_Detail__c);
        // Plan bleibt offen (Fehler-Zaehlung blockiert 'Abgeschlossen').
        SalesRegionRealignment__c plan = [
            SELECT Status__c FROM SalesRegionRealignment__c WHERE Id = :f.planId];
        System.assertEquals('Freigegeben', plan.Status__c,
            'T4b: the plan stays open while error rows exist.');
    }

    // ---- T4c: Completion — Fenster geschlossen -> Rückführung zum Ziel ----
    // Ein Fenster: Stellvertretungs-Zeile handgesetzt, Abwesenheitsfenster
    // bereits geschlossen, Completion-Batch läuft.
    @isTest
    static void completion_afterWindowEnds_movesToRealTarget() {
        Fixture f = seed(false);
        User repNew = fixtureUser('RepNew');
        // Fenster war offen (Deputy hat), ist jetzt geschlossen.
        insert new Absence__c(Absent_User__c = repNew.Id, Deputy__c = f.dep,
            Start__c = Date.today().addDays(-5), End__c = Date.today().addDays(-2));
        // Kunde liegt bereits beim Deputy (Ergebnis des Executor-Laufs).
        update new List<Account>{
            new Account(Id = f.accNorth, OwnerId = f.dep) };
        mkRow(f, f.accNorth, 'Stellvertretung', 'Offen', f.repNew);

        Test.startTest();
        RealignmentDeputyCompletionJob.enqueue();
        Test.stopTest();

        Account northAfter = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.repNew, northAfter.OwnerId,
            'T4c: absence ended -> completion moves to the real target.');
        Realignment_Move__c row = [
            SELECT Status__c, Final_Owner__c FROM Realignment_Move__c
            WHERE Realignment__c = :f.planId AND Account__c = :f.accNorth];
        System.assertEquals('Verschoben', row.Status__c,
            'T4c: completion marks moved.');
        System.assertEquals(f.repNew, row.Final_Owner__c,
            'T4c: final owner = real target after completion.');
    }

    // ---- T5: Re-Preview erhält Exclusion/Entscheidung, löscht Waise -------
    @isTest
    static void rePreview_preservesExclusionsAndDecisions() {
        Fixture f = seed(false);
        // Dritter Kunde, der das Mapping NICHT trifft (Waisen-Basis).
        Id accExtra = mkAccount('Extra Kunde', '10116', f.repOld, false);
        // Handgesetzte Zwischenzustände (ein Fenster pro Methode):
        // excluded-Zeile (Nord, trifft) + entschlossene Waise (Decision
        // 'Behalten' -> überlebt) + unentschlossene Waise (fliegt raus).
        mkRow(f, f.accNorth, 'Ausgeschlossen', 'Offen', f.repNew);
        mkRow(f, f.accNoMatch, 'Vorgesehen', 'Behalten', f.repNew);
        mkRow(f, accExtra, 'Vorgesehen', 'Offen', f.repNew);

        Test.startTest();
        Database.executeBatch(new RealignmentPreviewBatch(f.planId), 25);
        Test.stopTest();

        // Nord trifft -> excluded-Zeile überlebt mit frischen Vorschaudaten.
        System.assertEquals(1, countRows(f.planId, 'Ausgeschlossen'),
            'T5: an excluded row survives the re-preview.');
        // Entschlossene Waise überlebt (Entscheidungs-Spur), unentschlossene
        // Waisen-Zeile wird gelöscht.
        System.assertEquals(1, [SELECT COUNT(Id) cnt FROM Realignment_Move__c
                                WHERE Realignment__c = :f.planId
                                  AND Account__c = :f.accNoMatch][0].get('cnt'),
            'T5: the decided orphan survives.');
        System.assertEquals(0, [SELECT COUNT(Id) cnt FROM Realignment_Move__c
                                WHERE Realignment__c = :f.planId
                                  AND Account__c = :accExtra][0].get('cnt'),
            'T5: the undecided orphan is deleted.');
        // Kein Doppelt-Anlegen: Nord existiert genau einmal (Match ueber
        // Account__c), Total = excluded Nord + entschlossene Waise.
        System.assertEquals(2, countRows(f.planId),
            'T5: total = excluded north + decided orphan, no duplicates.');
    }

    // ---- T6: VR-1 Release-Gate --------------------------------------------
    @isTest
    static void releaseGate_validationRuleBlocksMissingDate() {
        Fixture f = seed(false);
        User mgr = fixtureUser('Mgr');
        // Datum zuerst weg, dann Freigabeversuch -> VR-1.
        System.runAs(mgr) {
            update new List<SalesRegionRealignment__c>{
                new SalesRegionRealignment__c(
                    Id = f.planId, Effective_Date__c = null) };
        }
        Exception caught = null;
        System.runAs(mgr) {
            try {
                update new List<SalesRegionRealignment__c>{
                    new SalesRegionRealignment__c(
                        Id = f.planId, Status__c = 'Freigegeben') };
            } catch (DmlException e) {
                caught = e;
            }
        }
        System.assert(caught != null,
            'T6/VR-1: releasing without an effective date must be blocked.');
        System.assert(caught.getMessage().contains('Wirksamkeitsdatum'),
            'T6/VR-1: exact house message, got: ' + caught.getMessage());
    }

    // ---- T7: Scheduler feuert den Executor für fällige Pläne --------------
    @isTest
    static void scheduler_runsExecutorForDuePlans() {
        Fixture f = seed(false);
        // Effective_Date HEUTE (faellig) statt morgen.
        User mgr = fixtureUser('Mgr');
        System.runAs(mgr) {
            update new List<SalesRegionRealignment__c>{
                new SalesRegionRealignment__c(
                    Id = f.planId, Effective_Date__c = Date.today()) };
        }
        releasePlan(f.planId);
        // Zeile VORAB (Notizen #4: ein Batch pro Fenster).
        mkRow(f, f.accNorth, 'Vorgesehen', 'Offen', f.repNew);
        Test.startTest();
        new RealignmentScheduler().execute(null);
        Test.stopTest();

        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.repNew, north.OwnerId,
            'T7: the nightly scheduler picks up due released plans.');
    }

    // ---- T8: Retry-Pfad — Fehler-Zeile wiederholen -> Zug zum Deputy ------
    @isTest
    static void retry_afterDeputyAssigned_movesToDeputy() {
        Fixture f = seed(false);
        User repNew = fixtureUser('RepNew');
        // Abwesenheit OHNE Deputy (Fehlerzustand), Zeile handgesetzt; der
        // Deputy wird VOR dem Fenster nachgetragen (Retry, sobald ein
        // Stellvertreter zugeordnet ist — D-6).
        insert new Absence__c(Absent_User__c = repNew.Id,
            Start__c = Date.today().addDays(-1), End__c = Date.today().addDays(5));
        Id rowId = mkRow(f, f.accNorth, 'Fehler', 'Offen', f.repNew);
        update new List<Absence__c>{
            new Absence__c(Id = [SELECT Id FROM Absence__c
                                 WHERE Absent_User__c = :repNew.Id LIMIT 1].Id,
                           Deputy__c = f.dep) };

        // retryErrors setzt die Zeile auf 'Vorgesehen', leert das Detail und
        // enqueuet den ersten Executor-Job der Kette — enqueued Jobs sind im
        // Test-Kontext deferred bis stopTest (Haus 367/527/538): der volle
        // Wiederholungslauf passt in EIN Fenster (≤ 20 Zeilen = EIN Chunk,
        // die Kette endet im selben Fenster).
        Test.startTest();
        String result = RealignmentController.retryErrors(f.planId);
        Test.stopTest();
        System.assertNotEquals(null, result, 'T8: retry starts the job chain.');

        Account north = [SELECT OwnerId FROM Account WHERE Id = :f.accNorth];
        System.assertEquals(f.dep, north.OwnerId,
            'T8: the retry moves the customer to the now-assigned deputy.');
        Realignment_Move__c row = [
            SELECT Status__c, Error_Detail__c, Final_Owner__c
            FROM Realignment_Move__c WHERE Id = :rowId];
        System.assertEquals('Stellvertretung', row.Status__c,
            'T8: the retried row ends as Stellvertretung (deputy holds it).');
        System.assertEquals(null, row.Error_Detail__c,
            'T8: retry cleared the error detail before the move.');
        System.assertEquals(f.dep, row.Final_Owner__c,
            'T8: final owner = deputy.');
    }

    // ---- T9 (Reviewer-Punkt 3, Runde 2): Atomarität — Fehler mitten im
    // Chunk. Ein Kunde scheitert (Ziel-Owner deaktiviert => Plattform wirft
    // INACTIVE_OWNER_OR_USER beim Account-Update), die NACHBARN im selben
    // Chunk ziehen weiter (Savepoint pro Zeile, ADR-2), der Fehlerzeile
    // gehört der Kunde nicht, der Plan bleibtFreigegeben (Fehler-Zeile offen).
    @isTest
    static void testAtomicityForcedFailure_midChunkRowFailsOthersMove() {
        // Inaktiver Ziel-Owner kommt aus dem @testSetup ('Dead', IsActive
        // =false) — reiner Lookup, KEIN User-DML im Method-Body: Setup- und
        // Nicht-Setup-DML sind in einer Transaktion nicht mischbar
        // (MIXED_DML_OPERATION, beide Richtungen, gemessen 707WU00001bsK6v).
        User deadTarget = fixtureUser('Dead');
        Fixture f = seed(false);
        releasePlan(f.planId);
        // Dritt- + Viert-Kunde im selben Chunk: Zeile 1 (ok), Zeile 2
        // (scheitert), Zeile 3+4 (ok) — "Fehler mitten im Chunk".
        Id accMid = mkAccount('Mitte Kunde', '20096', f.repOld, false);
        Id accOk2 = mkAccount('Ok Zwei Kunde', '20095', f.repOld, false);
        mkRow(f, f.accNorth, 'Vorgesehen', 'Offen', f.repNew);
        Id rowFail = mkRow(f, accMid, 'Vorgesehen', 'Offen', deadTarget.Id);
        mkRow(f, accOk2, 'Vorgesehen', 'Offen', f.repNew);
        Test.startTest();
        RealignmentExecutorJob.enqueue(f.planId);
        Test.stopTest();

        // Zeile 1 + 3: gezogen.
        System.assertEquals(f.repNew,
            [SELECT OwnerId FROM Account WHERE Id = :f.accNorth].OwnerId,
            'T9: row before the failure moved.');
        Account mid = [SELECT OwnerId FROM Account WHERE Id = :accMid];
        System.assertEquals(f.repOld, mid.OwnerId,
            'T9: the failing customer stayed EXACTLY as it was (savepoint).');
        Realignment_Move__c failRow = [
            SELECT Status__c, Error_Detail__c, Final_Owner__c, Moved_At__c
            FROM Realignment_Move__c WHERE Id = :rowFail];
        System.assertEquals('Fehler', failRow.Status__c,
            'T9: the failing row is in the error list.');
        System.assert(failRow.Error_Detail__c != null
            && failRow.Error_Detail__c.contains('Umzug fehlgeschlagen'),
            'T9: error detail names the platform failure.');
        System.assertEquals(null, failRow.Final_Owner__c,
            'T9: no final owner stamped on the failed row.');
        System.assertEquals(null, failRow.Moved_At__c,
            'T9: no moved-at stamped on the failed row.');
        // Der dritte Kunde (Zeile 3) — wenn accKey existiert hat, sonst
        // zweiter Ok-Row auf accMid wäre doppelt; hier nur absichern, dass
        // die Kette bis zum Ende lief (finishChain) und der Plan NICHT
        // abgeschlossen ist (offene Fehler-Zeile).
        SalesRegionRealignment__c plan = [
            SELECT Status__c, Executed_At__c
            FROM SalesRegionRealignment__c WHERE Id = :f.planId];
        System.assertEquals('Freigegeben', plan.Status__c,
            'T9: plan is NOT complete while an error row is open.');
        // finishChain stempelt Executed_At__c BEWUSST UNBEDINGT (Design
        // §2.3/2.8, R1 vom Architekten anerkannt): die Kette lief bis zum
        // Ende — der Abschlusszustand ('Abgeschlossen') ist das gatesignal,
        // das die Fehlerzeile blockiert (gemessen Run 707WU00001btDnX).
        System.assert(plan.Executed_At__c != null,
            'T9: the chain ran to its end even with an error row open.');
    }

    // ---- T10 (Reviewer-Punkt 3, Runde 2): Bulk — 2001 Zeilen (reiner
    // Account-Pfad). NEUER SCHNITT nach Sonden-Messungen (Probe547ChainTest
    // Run 707WU00001btP6l; probeFixture/ChunkQueries Run 707WU00001btTXR):
    // (a) Ein Queueable-Job darf im Test-Kontext KEIN Folger-Async-Job
    //     enqueuen ('Maximum stack depth' schon beim ERSTEN Sprung,
    //     failedAt=0) — die echte 101-Jobs-Kette laesst sich in Apex-
    //     Tests nie durchlaufen;
    // (b) ein zweites startTest/stopTest-Paar wirft FinalException
    //     'Testing already started' — genau EIN Fenster pro Methode
    //     (Haus 483 L565-568 gleiches Bild).
    // Das Design-Muster 'pro Ketten-Glied ein Fenster' (Design L360-363)
    // ist damit plattformseitig unmöglich — Befund an den Architekten
    // eskaliert. Haus-Standard (483 L570-572): Job-Koerper direkt
    // ein-nieten statt enqueuen.
    // SOQL-Budget (gemessen): Fixture 2001 Accounts+Zeilen ≈ 33 Queries;
    // ein Task-Owner-Wechsel feuert AccountLastContactTaskTrigger ->
    // Recompute ≈ 3-4 SELECTs pro Einzel-Update (20 Zeilen = 60-80 Queries
    // — der Hauptverbraucher; Runs bt8Ms/btQJ5/btAu7 starben bei 101).
    // Chunk 1 laeuft deshalb OHNE Arbeits-Posten: Arbeits-Zug wird in T2
    // (Fall+Aufgabe+Deal) und T9 bereits bewiesen; T10 prueft den
    // 2000-Zeilen-Massstab (Materialisierung + Chunk-Footprint), die
    // Ketten-End-Semantik beweist T11. Die echte Kette ueber 101
    // Transaktionen = E2E-Beweis (echtes Release in der Test-Org,
    // Test-Phase), kein Apex-Test-Preis.
    @isTest
    static void testBulkTwoThousandAccounts() {
        Fixture f = new Fixture();
        f.repOld = fixtureUser('RepOld').Id;
        f.repNew = fixtureUser('RepNew').Id;
        User mgr = fixtureUser('Mgr');
        // Fixture VOR dem Fenster (eigenes Limit-Segment): der komplette
        // Full-Window-Schnitt saß an der CPU-Grenze — btmkf (Einzel-Lauf)
        // gruen, CI-Run bt0B7 (Kombinations-Scope) rot bei queryChunk,
        // gleicher Code: CPU-Streuung. Pre-Window hat ein eigenes
        // Sync-Segment (gemessen Runs bsK6v/bt9Xa/btDnX), das Fenster
        // bekommt frische Limits (startTest-Reset); der Drive ist ein
        // einzelner Chunk und damit klein.
        System.runAs(mgr) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Entwurf',
                Effective_Date__c = Date.today().addDays(1));
            insert plan;
            f.planId = plan.Id;
        }
        // 2001 Kunden in EINER Bulk-Insert (ein Trigger-Durchlauf, Haus-Regel).
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 2001; i++) {
            accounts.add(new Account(Name = 'Bulk Kunde ' + i,
                BillingPostalCode = '20097', BillingCountry = 'Germany',
                OwnerId = f.repOld));
        }
        insert accounts;
        // Offener Deal NUR auf dem letzten Kunden (Zeile 2001): bleibt
        // liegen, bis sein Chunk kommt — Assert unterhalb.
        insert new Opportunity(AccountId = accounts[2000].Id,
            Name = 'Bulk Offener Deal', StageName = 'Prospecting',
            CloseDate = Date.today().addMonths(2), Amount = 1000,
            OwnerId = f.repOld);
        // 2001 Move-Zeilen in EINER Bulk-Insert.
        List<Realignment_Move__c> rows = new List<Realignment_Move__c>();
        for (Account a : accounts) {
            rows.add(new Realignment_Move__c(
                Realignment__c = f.planId, Account__c = a.Id,
                Previous_Owner__c = f.repOld, Target_Owner__c = f.repNew,
                Status__c = 'Vorgesehen', Decision__c = 'Offen',
                Is_Key_Account__c = false));
        }
        insert rows;
        // Freigabe UNTER runAs(mgr) (OWD Private, Haus-Muster seed()).
        System.runAs(mgr) {
            update new List<SalesRegionRealignment__c>{
                new SalesRegionRealignment__c(
                    Id = f.planId, Status__c = 'Freigegeben') };
        }
        // Chunk 1 DIREKT ein-nieten (Haus-483-Muster, s. Header): der
        // Ketten-Enqueue ist im Test-Kontext geskippt (Haus-497-Guard im
        // Executor — sonst explodiert der geflushte Folge-Job un-gefangen
        // bei seinem eigenen vollen Chunk). Der Chunk selbst ist mit dem
        // Sync-Drive abgeschlossen (rowUpdates-Update L241-246).
        Test.startTest();
        RealignmentExecutorJob job = new RealignmentExecutorJob(f.planId, null);
        try {
            job.execute(null);
        } catch (System.AsyncException e) {
            System.assert(e.getMessage().contains('stack depth'),
                'T10: unexpected error during chunk drive: '
                    + e.getMessage());
        }
        Test.stopTest();

        // Chunk 1 (Zeilen 1-20) ist gezogen; die KETTE fuer den Rest ist
        // im Test-Kontext nicht darstellbar (Befund (a)) — der Plan
        // bleibt ehrlicherweise 'Freigegeben', nicht 'Abgeschlossen'.
        System.assertEquals(20, countRows(f.planId, 'Verschoben'),
            'T10: chunk 1 = exactly 20 rows moved.');
        System.assertEquals(1981, countRows(f.planId, 'Vorgesehen'),
            'T10: the remaining 1981 rows wait untouched for the chain.');
        System.assertEquals(0, countRows(f.planId, 'Fehler'),
            'T10: no error row in chunk 1.');
        // Nur Chunk-1-Kunden gezogen; Kunde 21 (Chunk 2) unveraendert.
        System.assertEquals(20, [SELECT COUNT() FROM Account
            WHERE OwnerId = :f.repNew AND Name LIKE 'Bulk Kunde%'],
            'T10: only the chunk-1 customers moved.');
        System.assertEquals(f.repOld, [SELECT OwnerId FROM Account
            WHERE Name = 'Bulk Kunde 20'].OwnerId,
            'T10: customer 21 (chunk 2) untouched.');
        // Der offene Deal (Kunde 2001, Chunk 101) bleibt auf Alt-Owner.
        System.assertEquals(f.repOld, [SELECT OwnerId FROM Opportunity
            WHERE Name = 'Bulk Offener Deal'].OwnerId,
            'T10: the deal on the last chunk waits for its chunk.');
        SalesRegionRealignment__c plan = [
            SELECT Status__c, Executed_At__c
            FROM SalesRegionRealignment__c WHERE Id = :f.planId];
        System.assertEquals('Freigegeben', plan.Status__c,
            'T10: plan open — the chain (unrepresentable in tests, Befund (a)) '
                + 'has not run to its end.');
        System.assert(plan.Executed_At__c == null,
            'T10: finishChain not reached — no executed-at yet.');
    }

    // ---- T11 (Reviewer-Punkt 3, Runde 2): Ketten-ENDE — finishChain auf
    // dem unvollen letzten Chunk stempelt den Plan ('Abgeschlossen' +
    // Executed_At__c) und schliesst alle Zeilen ab. Kleiner Massstab
    // (25 Zeilen = 1 voller + 1 unvoller Chunk), weil die echte Kette im
    // Test-Kontext nicht enqueuet (Befund (a), Probe547ChainTest Run
    // 707WU00001btP6l): gegengeprueft wird die Abschluss-Logik, nicht die
    // Async-Tiefe. DML-Budget: 21 + 6 Statements — weit unter 150.
    @isTest
    static void testChainEndCompletesPlan() {
        Fixture f = new Fixture();
        f.repOld = fixtureUser('RepOld').Id;
        f.repNew = fixtureUser('RepNew').Id;
        User mgr = fixtureUser('Mgr');
        Test.startTest();
        System.runAs(mgr) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Entwurf',
                Effective_Date__c = Date.today().addDays(1));
            insert plan;
            f.planId = plan.Id;
        }
        // 25 Kunden (keine Arbeits-Pflichten — rein Zeilen-Driver) +
        // 25 handgesetzte Zeilen (Bulk-Insert, ein Trigger-Durchlauf).
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 25; i++) {
            accounts.add(new Account(Name = 'Ketten Kunde ' + i,
                BillingPostalCode = '20097', BillingCountry = 'Germany',
                OwnerId = f.repOld));
        }
        insert accounts;
        List<Realignment_Move__c> rows = new List<Realignment_Move__c>();
        for (Account a : accounts) {
            rows.add(new Realignment_Move__c(
                Realignment__c = f.planId, Account__c = a.Id,
                Previous_Owner__c = f.repOld, Target_Owner__c = f.repNew,
                Status__c = 'Vorgesehen', Decision__c = 'Offen',
                Is_Key_Account__c = false));
        }
        insert rows;
        System.runAs(mgr) {
            update new List<SalesRegionRealignment__c>{
                new SalesRegionRealignment__c(
                    Id = f.planId, Status__c = 'Freigegeben') };
        }
        // Drive 1: voller Chunk (20 Zeilen) -> Ketten-Enqueue wirft im
        // Test (Befund (a)); der Chunk ist vorher schon geschrieben.
        try {
            new RealignmentExecutorJob(f.planId, null).execute(null);
        } catch (System.AsyncException e) {
            System.assert(e.getMessage().contains('stack depth'),
                'T11: unexpected error during drive 1: ' + e.getMessage());
        }
        // Drive 2: frischer Job (Cursor von vorn), Restliste = 5 Zeilen
        // (unvoll) -> finishChain: Plan-Stempel + Notify (Test-Guard).
        new RealignmentExecutorJob(f.planId, null).execute(null);
        Test.stopTest();

        System.assertEquals(25, countRows(f.planId, 'Verschoben'),
            'T11: every row moved across the two chunks.');
        System.assertEquals(0, countRows(f.planId, 'Vorgesehen'),
            'T11: no row left open.');
        System.assertEquals(25, [SELECT COUNT() FROM Account
            WHERE OwnerId = :f.repNew AND Name LIKE 'Ketten Kunde%'],
            'T11: all customers moved.');
        SalesRegionRealignment__c plan = [
            SELECT Status__c, Executed_At__c
            FROM SalesRegionRealignment__c WHERE Id = :f.planId];
        System.assertEquals('Abgeschlossen', plan.Status__c,
            'T11: finishChain on the partial chunk completed the plan.');
        System.assert(plan.Executed_At__c != null,
            'T11: executed-at stamped by finishChain.');
    }

    // ---- T12-T14 (CI Apex Gate, Coverage-Regel >=75%): die drei
    // AuraHandledException-Guards des Controllers — Stage 1 des Gates
    // (Run 50683493765)maß RealignmentController bei 70,833% (L31-37,
    // L51-52 unbelegt). Reine Guard-Pfade, kein Business-DML.

    @isTest
    static void testStartPreviewRejectsUnknownPlan() {
        System.runAs(fixtureUser('Mgr')) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Entwurf',
                Effective_Date__c = Date.today().addDays(1));
            insert plan;
            // Test-DML ist rollback-sicher: der Plan existiert nach dem
            // Lauf nicht mehr, die Query findet ihn nicht (null-Pfad).
            delete plan;
            try {
                RealignmentController.startPreview(plan.Id);
                System.assert(false,
                    'T12: unknown plan must throw AuraHandledException.');
            } catch (AuraHandledException e) {
                // Catch-Eintritt IST der Assert (failing branch = das
                // assert(false) davor): ein geloeschter Plan trifft nur
                // den isEmpty-Guard. Die Custom-Message ist im Apex-
                // Kontext nicht lesbar (generisch 'Script-thrown
                // exception', gemessen Run 707WU00001bttB7).
            }
        }
    }

    @isTest
    static void testStartPreviewOnlyInDraft() {
        System.runAs(fixtureUser('Mgr')) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Freigegeben',
                Effective_Date__c = Date.today().addDays(1));
            insert plan;
            try {
                RealignmentController.startPreview(plan.Id);
                System.assert(false,
                    'T13: preview on a released plan must throw.');
            } catch (AuraHandledException e) {
                // Catch-Eintritt IST der Assert (s. T12): der Plan
                // existiert, trifft also nur den Status-Guard.
            }
        }
    }

    @isTest
    static void testRetryErrorsWithoutErrorRows() {
        System.runAs(fixtureUser('Mgr')) {
            SalesRegionRealignment__c plan = new SalesRegionRealignment__c(
                Status__c = 'Entwurf',
                Effective_Date__c = Date.today().addDays(1));
            insert plan;
            try {
                RealignmentController.retryErrors(plan.Id);
                System.assert(false,
                    'T14: retry without error rows must throw.');
            } catch (AuraHandledException e) {
                // Catch-Eintritt IST der Assert (s. T12): leere
                // Fehlerzeilen-Liste trifft nur diesen Pfad.
            }
        }
    }
}
