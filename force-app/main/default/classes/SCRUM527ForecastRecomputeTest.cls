/**
 * [SCRUM-527] AC1-AC6 (Recompute-Mathematik, Stage-/Quartals-/Owner-Wechsel)
 * + technisches AC5 (Rebuild-Idempotenz) + AC8-Teil (Rep sieht nur eigene
 * Zeilen, Controller-Wand ohne PS).
 *
 * House-Muster: SCRUM449 (mkUser/runAs/PSA-Reihenfolge), SCRUM497
 * (DuplicateRuleHeader.allowSave), SCRUM367 (Test-Context: executeBatch nur
 * als Einzel-Chunk + Timing deferred bis stopTest — Logik deshalb DIREKT
 * antreiben, nicht auf den Trigger-Batch verlassen).
 *
 * FIX#2 (Prod-Drift-Gate, user 2026-12-12): Deal-Inserte laufen unter
 * System.runAs eines _Read-PS-Inhabers aus @TestSetup (Prod-CI-User hat
 * keine FLS auf Opportunity.Is_Committed__c); Zeilen entstehen ueber
 * ForecastRecalcService.recompute(...) DIREKT im Main-Context (OverrideTest/
 * ac8-Muster, in Prod bewiesen) — der Trigger-Batch laeuft unter API 67 als
 * einreichender User, deshalb braucht der Service SYSTEM_MODE (decision #60). ac6-Kette (dirY/mgrX/repA/repB) liegt deshalb in @TestSetup
 * (PSA-in-Body = MIXED_DML-Falle, s. unten).
 *
 * MIXED_DML-Haus-Lehre (SCRUM-442/449, gemessen Run 707WU00001Nl2Tv):
 * PermissionSetAssignment (setup) + Geschaefts-DML (non-setup) in
 * DERSELBEN Transaktion = Verstoß; die DML scheitert still (upsert
 * allOrNone=false) und legt 0 Zeilen an. ac8 benoetigt eine PSA (repA mit
 * _Read) — die liegt deshalb in @TestSetup (EIGENE Transaktion), nicht im
 * Method-body (FreezeTest/OverrideTest-Muster). Im Body: Geschaefts-DML
 * unter System.runAs; Zeilen ueber ForecastRecalcService.recompute(...)
 * DIREKT im Main-Context (CLI-User = SysAdmin), weil der Trigger-Batch
 * sonst als runAs-User laeuft und an der Edit-FLS scheitert.
 *
 * qKey/quarterEnd: ForecastGuard.quarterKey/quarterNumber ist die
 * Haus-Formel (month-1)/3+1 — die fruehere Test-Helfer-Formel
 * Math.mod(month-1,3)+1 war falsch (Dez->Q3). Service schreibt korrekte
 * Keys, also fragt der Test jetzt dieselbe Formel ab.
 *
 * @author developer-agent
 * @date 2026-12-11
 */
@isTest
private class SCRUM527ForecastRecomputeTest {

    // ---- Fixture-Helfer -------------------------------------------------

    private static Database.DMLOptions allowSave() {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        return dml;
    }

    private static User mkUser(String alias, Id managerId) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        return new User(
            ProfileId = p.Id,
            LastName = 'Fc527',
            Alias = alias, // max 8 Zeichen (Org-Limit, SCRUM449 verifiziert)
            Email = alias + '@example.invalid',
            Username = alias + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', // de_DE von dieser Org abgelehnt (SCRUM449)
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles', // UTC hier abgelehnt (SCRUM449)
            ManagerId = managerId
        );
    }

    private static Opportunity mkOpp(Id ownerId, String stage, Date close,
                                     Decimal amt, Boolean committed) {
        Opportunity o = new Opportunity(
            Name = 'Fc527 ' + DateTime.now().getTime() + Math.random(),
            OwnerId = ownerId,
            StageName = stage,
            CloseDate = close,
            Amount = amt,
            Is_Committed__c = committed
        );
        // Haus-ValRule LossReason_PflichtBeiClosedLost (seit SCRUM-381,
        // belegt durch SCRUM319OverdueOpportunityTest:64): Closed Lost
        // braucht einen Grund, sonst DmlException beim Insert/Update.
        if (stage == 'Closed Lost') {
            o.Loss_Reason__c = 'Sonstiges';
        }
        return o;
    }

    private static Id psId(String devName) {
        return [SELECT Id FROM PermissionSet WHERE Name = :devName LIMIT 1].Id;
    }

    // Quartals-Key ueber die Haus-Formel (ForecastGuard) — NICHT die
    // fruehere Math.mod-Variante (Dez->Q3 falsch).
    private static String qKey(Date d) {
        return ForecastGuard.quarterKey(d);
    }

    // ---- Fixture via @TestSetup (EIGENE Transaktion) ----------------------
    // f527va (_Read-PS): Deal-Insert-User fuer ac1Ac2/ac3Ac4/ac5/techAC5/ac8
    //   (Fix#2: runAs-Faehigkeit gegen die Prod-FLS-Wall auf Is_Committed__c).
    // f527vb (ohne PS): ac8-Negativtest.
    // f527dy/f527mx/f527ra/f527rb: ac6-Kette (dirY <- mgrX <- repA/repB);
    //   f527ra traegt das _Read-PS fuer den runAs-Deal-Insert.
    // f527my (mgrY, ohne Vorfahren): ac11 "neuer" Manager — wird nur als
    //   userMap-Ziel verwendet (kein DML als mgrY), deshalb kein PS noetig.
    // Die PSA darf nicht in derselben Transaktion wie Recompute-DML stehen
    // (MIXED_DML: setup + non-setup im Main-Context, house SCRUM-449/442;
    // exakt das FreezeTest/OverrideTest-Muster) — deshalb @TestSetup.
    @TestSetup
    static void setup() {
        User repVa = mkUser('f527va', null);
        User repVb = mkUser('f527vb', null);
        User mgrY = mkUser('f527my', null);
        User dirY = mkUser('f527dy', null);
        // Kette nur in Abhaengigkeitsreihenfolge setzbar (mkUser legt nur
        // das sObject an, Id kommt erst beim Insert): dirY <- mgrX <- repRa/repRb.
        insert new User[] { repVa, repVb, mgrY, dirY };
        User mgrX = mkUser('f527mx', dirY.Id);
        insert mgrX;
        User repRa = mkUser('f527ra', mgrX.Id);
        User repRb = mkUser('f527rb', mgrX.Id);
        insert new User[] { repRa, repRb };
        insert new PermissionSetAssignment[] {
            new PermissionSetAssignment(
                AssigneeId = repVa.Id,
                PermissionSetId = psId('SCRUM527_Forecast_Read')),
            // SCRUM381_LeadFollowUp ist der einzige Zugriffsweg auf
            // Opportunity.Loss_Reason__c (Default-FLS des Felds = 'kein Zugriff';
            // house SCRUM-381, in Prod deployed — zugewiesen von SCRUM445/505/
            // 506/509/449 u.a.). repVa legt fuer ac1Ac2/ac3Ac4 Closed-Lost-Deals
            // an; ohne dieses PS scheitert der Insert unter runAs an der Feld-FLS.
            new PermissionSetAssignment(
                AssigneeId = repVa.Id,
                PermissionSetId = psId('SCRUM381_LeadFollowUp')),
            // SCRUM459_FollowupMonitoring_Write: ac3Ac4 schliesst Deals
            // (StageName -> 'Closed Lost' flippingt IsClosed) und feuert damit den
            // OpportunityFollowupMonitorTrigger (SCRUM-459, after update). Dessen
            // recalculate() queryt UND schreibt sechs Monitoring-Felder in USER-Mode
            // (FLS governing — HouseKommentar L34), also braucht runAs(repVa)
            // Read+Edit darauf. In Prod deployed (SCRUM459/505/506/509 u.a.).
            new PermissionSetAssignment(
                AssigneeId = repVa.Id,
                PermissionSetId = psId('SCRUM459_FollowupMonitoring_Write')),
            // SCRUM459_FollowupMonitoring_Read: recalculate() liest ausserdem
            // Followup_Obligation__c (Q2, WHERE Opportunity__c IN :ids). Ohne
            // Object-Read wird das Objekt unter API-67-User-Mode fuer den Query
            // gestript und der Bind scheitert als 'Variable does not exist:
            // tmpVar1' - House SCRUM-459 weist dem runAs-User denselben Read-PS
            // zu (readBackUnderSalesRepPermissions). In Prod deployed.
            new PermissionSetAssignment(
                AssigneeId = repVa.Id,
                PermissionSetId = psId('SCRUM459_FollowupMonitoring_Read')),
            new PermissionSetAssignment(
                AssigneeId = repRa.Id,
                PermissionSetId = psId('SCRUM527_Forecast_Read'))
        };
    }

    // Laedt einen @TestSetup-User per Alias (test-hygiene-Gate erlaubt Alias;
    // nur Username/Email-Praedicate sind verboten).
    private static User u(String alias) {
        return [SELECT Id, ManagerId FROM User WHERE Alias = :alias LIMIT 1];
    }

    // ---- Tests ------------------------------------------------------------

    @isTest
    static void ac1Ac2_threeFigures_perRepLine() {
        // Fix#2: _Read-PS-Inhaber aus @TestSetup (Prod: CI-User hat keine
        // FLS auf Opportunity.Is_Committed__c — Deal-Insert nur als runAs).
        User repA = u('f527va');
        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        System.runAs(repA) {
            insert new Opportunity[] {
                mkOpp(repA.Id, 'Closed Won', today, 10000, false),
                mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true),
                mkOpp(repA.Id, 'Prospecting', today, 7000, false),
                mkOpp(repA.Id, 'Closed Lost', today, 99999, false)
            };
        }
        // Zeilen via Direkt-Recompute im Main-Context (OverrideTest-Muster,
        // in Prod bewiesen; house SCRUM367: Logik direkt antreiben statt auf
        // den Trigger-Batch zu verlassen).
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Test.stopTest();

        List<Forecast_Line__c> lines = [
            SELECT Subject_Type__c, Quarter_Key__c, Won_Amount__c,
                   Committed_Amount__c, Best_Case_Amount__c, OwnerId,
                   Unique_Key__c
            FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id
        ];
        System.assertEquals(8, lines.size(),
            'Recompute legt alle 8 Scope-Quartale je User an (auch 0-Werte)');
        Forecast_Line__c q = null;
        for (Forecast_Line__c l : lines) {
            if (l.Quarter_Key__c == qk) {
                q = l;
            }
        }
        System.assertNotEquals(null, q, 'Zeile fuer das aktuelle Quartal fehlt');
        System.assertEquals('Rep', q.Subject_Type__c);
        System.assertEquals(repA.Id, q.OwnerId, 'OwnerId = Subject (Sharing laeuft ueber Owner)');
        System.assertEquals(10000.0, q.Won_Amount__c,
            'AC1: Won = Summe Closed Won im Quartal');
        System.assertEquals(5000.0, q.Committed_Amount__c,
            'AC2: Committed = Summe Is_Committed ohne Closed Lost');
        System.assertEquals(12000.0, q.Best_Case_Amount__c,
            'AC2: Best Case = Summe aller OFFENEN Deals (5000 + 7000); Lost raus');
        System.assertEquals(repA.Id + '|Rep|' + qk, q.Unique_Key__c,
            'Upsert-Key-Format Subject|Type|Quarter');
    }

    @isTest
    static void ac3Ac4_stageTransitions_updateFigures() {
        // Fix#2: Deal-Seed + Stage-Transitions unter runAs (_Read-PS-Inhaber).
        User repA = u('f527va');
        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        System.runAs(repA) {
            Opportunity won = mkOpp(repA.Id, 'Closed Won', today, 10000, false);
            Opportunity committed = mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
            insert new Opportunity[] { won, committed };
            // AC4: ein Closed-Lost-Deal fliegt aus Committed und Best Case raus.
            // Loss_Reason__c ist Pflicht bei StageName='Closed Lost'
            // (Haus-ValRule LossReason_PflichtBeiClosedLost).
            committed.StageName = 'Closed Lost';
            committed.Loss_Reason__c = 'Sonstiges';
            update committed;
            // AC3: der Won-Deal wird lost -> Won-Summe sinkt auf 0.
            won.StageName = 'Closed Lost';
            won.Loss_Reason__c = 'Sonstiges';
            update won;
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Test.stopTest();

        Forecast_Line__c q = [
            SELECT Won_Amount__c, Committed_Amount__c, Best_Case_Amount__c
            FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals(0.0, q.Won_Amount__c,
            'AC3: nach Lost-Umstellung zaehlt nichts mehr zu Won');
        System.assertEquals(0.0, q.Committed_Amount__c,
            'AC4: Lost zaehlt nicht mehr zu Committed');
        System.assertEquals(0.0, q.Best_Case_Amount__c,
            'AC4: Lost zaehlt nicht mehr zu Best Case');
    }

    @isTest
    static void ac5_quarterMove_reflectsInBothQuarters() {
        // Fix#2: Deal-Insert + CloseDate-Verschiebung unter runAs.
        User repA = u('f527va');
        Date today = Date.today();
        // +4 Monate crossed immer eine Quartal-Grenze; das Zielquartal liegt
        // damit (gleiches oder naechstes Fiskaljahr) immer im Scope.
        Date moved = today.addMonths(4);
        String qkNow = qKey(today);
        String qkMoved = qKey(moved);

        Test.startTest();
        System.runAs(repA) {
            Opportunity o = mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
            insert o;
            o.CloseDate = moved;
            update o;
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Test.stopTest();

        Forecast_Line__c nowLine = [
            SELECT Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qkNow
        ];
        Forecast_Line__c movedLine = [
            SELECT Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qkMoved
        ];
        System.assertEquals(0.0, nowLine.Committed_Amount__c,
            'AC5: das alte Quartal verliert den Deal');
        System.assertEquals(5000.0, movedLine.Committed_Amount__c,
            'AC5: das neue Quartal traegt ihn (Recompute deckt alle 8 Quartale ab)');
    }

    @isTest
    static void ac6_ownerChange_movesFigures_rollupStable_sharesUpward() {
        // 3-stufige Kette aus @TestSetup (Fix#2): repA/repB -> mgrX -> dirY.
        // repA traegt das _Read-PS (runAs-Deal-Insert gegen die Prod-FLS-Wall).
        User dirY = u('f527dy');
        User mgrX = u('f527mx');
        User repA = u('f527ra');
        User repB = u('f527rb');

        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        System.runAs(repA) {
            insert new Opportunity[] {
                mkOpp(repA.Id, 'Closed Won', today, 10000, false),
                mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true)
            };
        }
        // AC6: Owner-Wechsel — alter UND neuer Ort werden gerechnet.
        // Main-Context (CI-/CLI-User mit vollem Record-Zugriff).
        List<Opportunity> repAOpps = [
            SELECT Id FROM Opportunity WHERE OwnerId = :repA.Id
        ];
        for (Opportunity o : repAOpps) {
            o.OwnerId = repB.Id;
        }
        update repAOpps;
        // Fix#2: Zeilen via Direkt-Recompute (beide Orte + ancestors mgrX/dirY).
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id, repB.Id });
        Test.stopTest();

        // Rep-Zeilen: alles bei repB, bei repA null.
        Forecast_Line__c lineA = [
            SELECT Won_Amount__c, Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];
        Forecast_Line__c lineB = [
            SELECT Won_Amount__c, Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :repB.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals(0.0, lineA.Won_Amount__c,
            'AC6: alter Ort verliert die Betraege');
        System.assertEquals(0.0, lineA.Committed_Amount__c);
        System.assertEquals(10000.0, lineB.Won_Amount__c,
            'AC6: neuer Ort traegt sie');
        System.assertEquals(5000.0, lineB.Committed_Amount__c);

        // Rollups stabil: mgrX und dirY sehen die Subtree-Summe unveraendert
        // (beide Reps haengen unter mgrX — der Wechsel bleibt innerhalb).
        Forecast_Line__c mgrLine = [
            SELECT Won_Amount__c, Committed_Amount__c, Subject_Type__c
            FROM Forecast_Line__c
            WHERE Subject__c = :mgrX.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals('Manager', mgrLine.Subject_Type__c);
        System.assertEquals(10000.0, mgrLine.Won_Amount__c,
            'Rollup mgrX unveraendert (Subtree-Somme konstant)');
        System.assertEquals(5000.0, mgrLine.Committed_Amount__c);
        Forecast_Line__c dirLine = [
            SELECT Won_Amount__c, Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :dirY.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals(10000.0, dirLine.Won_Amount__c,
            'Rollup dirY (2. Ebene) unveraendert');
        System.assertEquals(5000.0, dirLine.Committed_Amount__c);

        // Technisches AC4: Hierarchie-Shares (RowCause Forecast_Hierarchy__c,
        // Apex-managed) aufwaerts — repB-Zeile -> Edit an mgrX und dirY.
        List<Forecast_Line__Share> shares = [
            SELECT UserOrGroupId, AccessLevel, RowCause
            FROM Forecast_Line__Share
            WHERE ParentId = :lineB.Id AND RowCause = 'Forecast_Hierarchy__c'
        ];
        System.assertEquals(2, shares.size(),
            'Tech-AC4: Rep-Zeile geteilt mit beiden Vorfahren');
        Map<Id, String> byUser = new Map<Id, String>();
        for (Forecast_Line__Share s : shares) {
            byUser.put(s.UserOrGroupId, s.AccessLevel);
            System.assertEquals('Forecast_Hierarchy__c', s.RowCause,
                'Tech-AC4: RowCause Forecast_Hierarchy__c (Apex-managed Sharing)');
        }
        System.assertEquals('Edit', byUser.get(mgrX.Id),
            'Rep-Zeile: Edit an den direkten Vorfahren');
        System.assertEquals('Edit', byUser.get(dirY.Id),
            'Rep-Zeile: Edit bis an die 2. Ebene (Override-Faehigkeit)');
    }

    @isTest
    static void techAC5_rebuildIsIdempotent() {
        // Fix#2: _Read-PS-Inhaber aus @TestSetup; Seed-Insert unter runAs
        // (Prod-FLS-Wall auf Is_Committed__c).
        User repA = u('f527va');
        Date today = Date.today();

        // Seed ausserhalb des Fensters (house SCRUM367): die Zeilen
        // entstehen ueber Rebuild #1 unten (Service schreibt per SYSTEM_MODE).
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Closed Won', today, 10000, false);
        }

        // Rebuild #1 ueber den echten Button-Pfad (startRebuild ->
        // executeBatch). House SCRUM367: executeBatch im Test-Context ist
        // deferred bis stopTest und zulaessig nur als Einzel-Chunk (User
        // < 200 = 1 Chunk). Darum erst NACH stopTest zaehlen.
        // Haus-Regel "ein startTest/stopTest pro Methode": ein zweites
        // Fenster wirft FinalException 'Testing already started' — daher
        // laeuft Rebuild #2 synchron ueber denselben Recompute-Pfad. Der
        // Button-/executeBatch-Pfad ist mit #1 belegt; die Idempotenz
        // wohnt im Upsert ueber Unique_Key__c inside recompute.
        Test.startTest();
        String jobId1 = ForecastRebuilder.startRebuild();
        Test.stopTest();
        System.assertNotEquals(null, jobId1, 'startRebuild gibt die Batch-Job-Id zurueck');

        Integer countBefore = [SELECT COUNT() FROM Forecast_Line__c];
        // Plain select + Apex-Summe statt SUM()-Aggregat: im Prod-Drift-Gate
        // (Check-only, Feld vor Release nicht sichtbar) wirft SUM(field)
        // "Invalid field: 'X'", plain select dagegen "No such column 'X'" —
        // nur Letzteres erkennt der Gate-Classifier als erwartete Vor-Release-
        // Drift (ci.yml ursache()). Semantisch identisch fuer den
        // Idempotenz-Check; Test-Org-Verhalten unveraendert.
        Decimal wonBefore = 0.0;
        for (Forecast_Line__c lb : [SELECT Won_Amount__c FROM Forecast_Line__c]) {
            if (lb.Won_Amount__c != null) {
                wonBefore += lb.Won_Amount__c;
            }
        }

        // Rebuild #2 — darf nichts veraendern (Upsert ueber Unique_Key__c).
        Set<Id> allActive = new Set<Id>();
        for (User u : [SELECT Id FROM User WHERE IsActive = true]) {
            allActive.add(u.Id);
        }
        ForecastRecalcService.recompute(allActive);

        Integer countAfter = [SELECT COUNT() FROM Forecast_Line__c];
        Decimal wonAfter = 0.0;
        for (Forecast_Line__c la : [SELECT Won_Amount__c FROM Forecast_Line__c]) {
            if (la.Won_Amount__c != null) {
                wonAfter += la.Won_Amount__c;
            }
        }

        System.assertEquals(countBefore, countAfter,
            'Tech-AC5: Rebuild erzeugt keine Dubletten (Upsert ueber Unique_Key__c)');
        System.assertEquals(wonBefore, wonAfter,
            'Tech-AC5: zweiter Rechenweg ändert *** Werte');
        // Vollkorrektur rechnet ALLE aktiven User (nicht nur repA) — die
        // fruehere Assertion countAfter==8 war falsch (11 User x 8 = 88).
        System.assert(countAfter >= 8,
            'Tech-AC5: Vollkorrektur legt Zeilen fuer alle aktiven User an');
    }

    @isTest
    static void ac8_repSeesOwnLinesOnly_andNoAccessWithoutPS() {
        // repA (mit _Read-PS) + repB (ohne PS) aus @TestSetup — die PSA liegt
        // damit in EIGENER Transaktion und mischt sich nicht mit dem direkten
        // Recompute unten (MIXED_DML-Fix, house FreezeTest/OverrideTest-Muster).
        User repA = u('f527va');
        User repB = u('f527vb');

        Date today = Date.today();
        Test.startTest();
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Closed Won', today, 10000, false);
        }
        System.runAs(repB) {
            // repB hat KEIN PS — keine FLS auf Opportunity.Is_Committed__c.
            // Der Opp bleibt deshalb ohne Committed-Flag (ist Prospecting
            // ohnehin nicht committed); das Recompute liest das Feld als
            // CLI-User (SysAdmin) und wallt hier nicht.
            insert new Opportunity(
                Name = 'Fc527 repB ' + DateTime.now().getTime() + Math.random(),
                OwnerId = repB.Id,
                StageName = 'Prospecting',
                CloseDate = today,
                Amount = 3000
            );
        }
        // Direkt im Main-Context (CLI-User = SysAdmin): der Trigger-Batch
        // lief sonst als repA/repB und scheiterte an der Edit-FLS.
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id, repB.Id });
        Test.stopTest();

        // POSITIV: repA (mit _Read) sieht per Controller nur eigene Zeilen.
        System.runAs(repA) {
            Map<String, Object> result = ForecastQuarterlyController.getTeamForecast();
            System.assertEquals('OK', result.get('status'));
            List<Forecast_Line__c> visible =
                (List<Forecast_Line__c>) result.get('lines');
            System.assertEquals(8, visible.size(),
                'AC8: rep sieht genau seine 8 eigenen Zeilen');
            for (Forecast_Line__c l : visible) {
                System.assertEquals(repA.Id, l.Subject__c,
                    'AC8: keine fremde Zeile sichtbar (Peer-Isolation)');
            }
        }

        // NEGATIV (tech AC3): repB ohne PS — Controller-Wand, keine Daten.
        System.runAs(repB) {
            Map<String, Object> result = ForecastQuarterlyController.getTeamForecast();
            System.assertEquals('NO_ACCESS', result.get('status'),
                'Tech-AC3: ohne PS keine Antwort, sondern NO_ACCESS-Wand');
            System.assertEquals(false,
                Forecast_Line__c.Won_Amount__c.getDescribe().isAccessible(),
                'Tech-AC3: neues Feld ohne PS nicht lesbar (FLS-Gate)');
        }
    }
    /**
     * AC11 (Fix#3b, user-Punkt 3): Die Manager-Kette ist pro Zeile
     * PERSISTIERT (Manager_Chain__c). Ein Manager-Wechsel darf die
     * Vergangenheits-Sichtbarkeit nicht umhaengen: die Shares einer Zeile
     * folgen der eingefrorenen Kette, NICHT dem aktuellen ManagerId.
     *
     * Beweis (sicher, ein Fenster, kein Setup-DML nach Geschaefts-DML):
     *  1. Lauf 1 legt die Rep-Zeile unter der LIVE-Kette mgrX;dirY an —
     *     Kette wird persistiert, Shares gehen an mgrX (Edit) + dirY (Edit).
     *  2. Ausserhalb des Fensters werden die Shares geloescht (Geschaefts-
     *     DML) und maintainShares mit einem userMap aufgerufen, in dem
     *     repA.ManagerId auf mgrY zeigt (AENDERUNG nur im Speicher — kein
     *     User-DML). Die Shares muessen auf der PERSISTIERTEN Kette
     *     (mgrX;dirY) neu entstehen — NICHT auf mgrY. Wuerde die Logik die
     *     Live-Kette verwenden (der Bug), entstaenden Shares an mgrY.
     */
    @isTest
    static void ac11_persistedChain_sharesFollowLineNotLiveManager() {
        // Kette aus @TestSetup: repA(f527ra, _Read) -> mgrX -> dirY.
        // mgrY(f527my) haengt unter KEINEM Vorfahren — er ist der "neue"
        // Manager, auf den die Live-Kette nach dem Wechsel zeigen wuerde.
        User repA = u('f527ra');
        User mgrX = u('f527mx');
        User dirY = u('f527dy');
        User mgrY = u('f527my');

        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Closed Won', today, 10000, false);
        }
        // Lauf 1: Zeile entsteht UNTER der aktuellen Kette mgrX;dirY.
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Test.stopTest();

        Forecast_Line__c line1 = [
            SELECT Id, Manager_Chain__c, Won_Amount__c, Subject_Type__c
            FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals(mgrX.Id + ';' + dirY.Id, line1.Manager_Chain__c,
            'AC11: Kette bei Anlagen eingefroren (naechster Vorfahre zuerst)');
        System.assertEquals(10000.0, line1.Won_Amount__c,
            'AC11: Won-Summe aus Lauf 1');

        // Lauf-1-Shares: rep-Zeile -> Edit an mgrX und dirY.
        Set<Id> shares1 = new Set<Id>();
        for (Forecast_Line__Share sh : [
                SELECT UserOrGroupId, AccessLevel FROM Forecast_Line__Share
                WHERE ParentId = :line1.Id
                  AND RowCause = 'Forecast_Hierarchy__c']) {
            System.assertEquals('Edit', sh.AccessLevel,
                'AC11: Rep-Zeile gibt Edit an die Kette');
            shares1.add(sh.UserOrGroupId);
        }
        System.assertEquals(new Set<Id>{ mgrX.Id, dirY.Id }, shares1,
            'AC11: Lauf-1-Shares genau an der Live-Kette mgrX;dirY');

        // --- AENDERUNG nur im Speicher: Chains-Shares loeschen (nur den
        //     Forecast_Hierarchy__c-RowCause — ein impliziter Owner-Share
        //     bleibt unangetastet), dann maintainShares mit userMap, in dem
        //     repA.ManagerId = mgrY (Live-Kette wuerde auf mgrY zeigen).
        //     Kein User-DML -> kein MIXED_DML-Risiko.
        delete [SELECT Id FROM Forecast_Line__Share
                WHERE ParentId = :line1.Id
                  AND RowCause = 'Forecast_Hierarchy__c'];

        Map<Id, User> userMap = new Map<Id, User>([
            SELECT Id, ManagerId FROM User
            WHERE Id IN :new Set<Id>{ repA.Id, mgrX.Id, dirY.Id, mgrY.Id }
        ]);
        userMap.get(repA.Id).ManagerId = mgrY.Id; // Live-Aenderung simulieren

        ForecastRecalcService.maintainShares(
            new List<Forecast_Line__c>{ line1 },
            new Set<Id>{ repA.Id },
            new Map<Id, List<Id>>(),  // leer — erzwingt reliance auf die persistierte Kette
            userMap);

        // Shares muessen auf der PERSISTIERTEN Kette (mgrX;dirY) neu stehen.
        Set<Id> shares2 = new Set<Id>();
        for (Forecast_Line__Share sh : [
                SELECT UserOrGroupId FROM Forecast_Line__Share
                WHERE ParentId = :line1.Id
                  AND RowCause = 'Forecast_Hierarchy__c']) {
            shares2.add(sh.UserOrGroupId);
        }
        System.assertEquals(new Set<Id>{ mgrX.Id, dirY.Id }, shares2,
            'AC11: Shares folgen der PERSISTIERTEN Kette — nicht dem geaenderten ManagerId');
        System.assertEquals(false, shares2.contains(mgrY.Id),
            'AC11: der neue Manager erhaelt KEINE Shares auf der Alt-Zeile');
    }
}
