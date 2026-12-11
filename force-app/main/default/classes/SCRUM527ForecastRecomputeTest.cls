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

    // ---- ac8-Fixture via @TestSetup -------------------------------------
    // repA (mit _Read-PS) + repB (ohne PS) in EIGENER Transaktion. Die PSA
    // darf nicht in derselben Transaktion wie ac8s Recompute-DML stehen
    // (MIXED_DML: setup + non-setup im Main-Context, house SCRUM-449/442;
    // exakt das FreezeTest/OverrideTest-Muster). Eigene Aliase (f527va/
    // f527vb), damit die uebrigen Methoden ihre f527ra/rb/dy/mx-User behalten.
    @TestSetup
    static void setup() {
        User repA = mkUser('f527va', null);
        User repB = mkUser('f527vb', null);
        insert new User[] { repA, repB };
        insert new PermissionSetAssignment(
            AssigneeId = repA.Id,
            PermissionSetId = psId('SCRUM527_Forecast_Read'));
    }

    // Laedt einen @TestSetup-User per Alias (test-hygiene-Gate erlaubt Alias;
    // nur Username/Email-Praedicate sind verboten).
    private static User u(String alias) {
        return [SELECT Id, ManagerId FROM User WHERE Alias = :alias LIMIT 1];
    }

    // ---- Tests ------------------------------------------------------------

    @isTest
    static void ac1Ac2_threeFigures_perRepLine() {
        User repA = mkUser('f527ra', null);
        insert repA;
        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        insert new Opportunity[] {
            mkOpp(repA.Id, 'Closed Won', today, 10000, false),
            mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true),
            mkOpp(repA.Id, 'Prospecting', today, 7000, false),
            mkOpp(repA.Id, 'Closed Lost', today, 99999, false)
        };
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
        User repA = mkUser('f527ra', null);
        insert repA;
        Date today = Date.today();
        String qk = qKey(today);

        Opportunity won = mkOpp(repA.Id, 'Closed Won', today, 10000, false);
        Opportunity committed = mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        insert new Opportunity[] { won, committed };

        Test.startTest();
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
        User repA = mkUser('f527ra', null);
        insert repA;
        Date today = Date.today();
        // +4 Monate crossed immer eine Quartal-Grenze; das Zielquartal liegt
        // damit (gleiches oder naechstes Fiskaljahr) immer im Scope.
        Date moved = today.addMonths(4);
        String qkNow = qKey(today);
        String qkMoved = qKey(moved);

        Opportunity o = mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        insert o;

        Test.startTest();
        o.CloseDate = moved;
        update o;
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
        // 3-stufige Kette: repA/repB -> mgrX -> dirY (AC6 + AC7-Material).
        User dirY = mkUser('f527dy', null);
        insert dirY;
        User mgrX = mkUser('f527mx', dirY.Id);
        insert mgrX;
        User repA = mkUser('f527ra', mgrX.Id);
        User repB = mkUser('f527rb', mgrX.Id);
        insert new User[] { repA, repB };

        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        insert new Opportunity[] {
            mkOpp(repA.Id, 'Closed Won', today, 10000, false),
            mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true)
        };
        // AC6: Owner-Wechsel — alter UND neuer Ort werden gerechnet.
        List<Opportunity> repAOpps = [
            SELECT Id FROM Opportunity WHERE OwnerId = :repA.Id
        ];
        for (Opportunity o : repAOpps) {
            o.OwnerId = repB.Id;
        }
        update repAOpps;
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

        // Technisches AC4: manuelle Shares (RowCause Manual) aufwaerts —
        // repB-Zeile -> Edit an mgrX und dirY.
        List<Forecast_Line__Share> shares = [
            SELECT UserOrGroupId, AccessLevel, RowCause
            FROM Forecast_Line__Share
            WHERE ParentId = :lineB.Id AND RowCause = 'Manual'
        ];
        System.assertEquals(2, shares.size(),
            'Tech-AC4: Rep-Zeile geteilt mit beiden Vorfahren');
        Map<Id, String> byUser = new Map<Id, String>();
        for (Forecast_Line__Share s : shares) {
            byUser.put(s.UserOrGroupId, s.AccessLevel);
            System.assertEquals('Manual', s.RowCause,
                'Tech-AC4: RowCause Manual (manuelles Sharing)');
        }
        System.assertEquals('Edit', byUser.get(mgrX.Id),
            'Rep-Zeile: Edit an den direkten Vorfahren');
        System.assertEquals('Edit', byUser.get(dirY.Id),
            'Rep-Zeile: Edit bis an die 2. Ebene (Override-Faehigkeit)');
    }

    @isTest
    static void techAC5_rebuildIsIdempotent() {
        User repA = mkUser('f527ra', null);
        insert repA;
        Date today = Date.today();

        // Seed ausserhalb des Fensters: der Trigger-Inline-Batch laeuft hier
        // synchron (house SCRUM367) und legt repA-Zeilen an (Won=10000).
        insert mkOpp(repA.Id, 'Closed Won', today, 10000, false);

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
        AggregateResult sumBefore = [SELECT SUM(Won_Amount__c) total FROM Forecast_Line__c];
        Decimal wonBefore = sumBefore.get('total') == null ? 0.0 : (Decimal) sumBefore.get('total');

        // Rebuild #2 — darf nichts veraendern (Upsert ueber Unique_Key__c).
        Set<Id> allActive = new Set<Id>();
        for (User u : [SELECT Id FROM User WHERE IsActive = true]) {
            allActive.add(u.Id);
        }
        ForecastRecalcService.recompute(allActive);

        Integer countAfter = [SELECT COUNT() FROM Forecast_Line__c];
        AggregateResult sumAfter = [SELECT SUM(Won_Amount__c) total FROM Forecast_Line__c];
        Decimal wonAfter = sumAfter.get('total') == null ? 0.0 : (Decimal) sumAfter.get('total');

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
}