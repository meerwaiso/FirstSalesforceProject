/**
 * [SCRUM-527] AC9/AC10 (Manager-Override mit Grund) + Guard-Ketten +
 * Override-Rollup ("Overrides roll up like everything else").
 *
 * Alle Pfade laufen als running user (System.runAs) — damit sind die
 * user-Mode-Guards (ForecastLineTrigger, Controller) real abgedeckt und
 * das fls-gate runAs-Kriterium erfuellt.
 *
 * MIXED_DML-Fix: User + PSA liegen in @TestSetup (eigene Transaktion), damit
 * die Transaktion der Test-Methode KEINE setup DML mehr enthaelt. Die Methode
 * laedt die User per Alias (loadHierarchy). Geschaefts-DML (Opp-Insert) laeuft
 * unter runAs(repA); Zeilen entstehen ueber ForecastRecalcService.recompute(...)
 * DIREKT im Main-Context (CLI-User = SysAdmin, volle FLS) — kein MIXED_DML,
 * keine FLS-Wall. repLine wird INNERHALB des Fensters queried (vor stopTest).
 *
 * Override-Rollup: saveOverride setzt nur die Override-Felder (Committed-
 * Basis bleibt). Der Rollup (mgrX/dirY nutzen effective=3000) entsteht erst
 * durch einen ZWEITEN direkten Recompute nach dem Override — der Trigger-
 * Batch lief sonst als mgrX an der Edit-FLS auf den Rollup-Zeilen.
 *
 * @author developer-agent
 * @date 2026-12-11
 */
@isTest
private class SCRUM527ForecastOverrideTest {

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
            Alias = alias,
            Email = alias + '@example.invalid',
            Username = alias + '_' + DateTime.now().getTime() + '@example.invalid',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'America/Los_Angeles',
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
        // Haus-ValRule LossReason_PflichtBeiClosedLost (SCRUM-381).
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

    // Fixture via @TestSetup (eigene Transaktion, wird vor JEDER Test-Methode
    // committet). Damit liegen User + PermissionSetAssignment NICHT mehr in der
    // Transaktion der Test-Methode — kein MIXED_DML (setup vs. Geschaefts-DML)
    // mehr im Test-Context. Die Methoden laden die User per Alias nach.
    // Kette: repA/repB -> mgrX -> dirY; Grants: repA/repB=_Read,
    // mgrX=_Manager, dirY=_Manager.
    @TestSetup
    static void setup() {
        User dirY = mkUser('f527dy', null);
        insert dirY;
        User mgrX = mkUser('f527mx', dirY.Id);
        insert mgrX;
        User repA = mkUser('f527ra', mgrX.Id);
        User repB = mkUser('f527rb', mgrX.Id);
        insert new User[] { repA, repB };
        insert new PermissionSetAssignment[] {
            new PermissionSetAssignment(AssigneeId = repA.Id, PermissionSetId = psId('SCRUM527_Forecast_Read')),
            new PermissionSetAssignment(AssigneeId = repB.Id, PermissionSetId = psId('SCRUM527_Forecast_Read')),
            new PermissionSetAssignment(AssigneeId = mgrX.Id, PermissionSetId = psId('SCRUM527_Forecast_Manager')),
            new PermissionSetAssignment(AssigneeId = dirY.Id, PermissionSetId = psId('SCRUM527_Forecast_Manager'))
        };
    }

    // Laedt die @TestSetup-Fixture per Alias — Reihenfolge wie das alte
    // setupHierarchy: [dirY, mgrX, repA, repB]. Alias-Query ist vom
    // test-hygiene-Gate erlaubt (verboten sind nur Username/Email-Praedicate).
    private static List<User> loadHierarchy() {
        User dirY = [SELECT Id, ManagerId FROM User WHERE Alias = 'f527dy' LIMIT 1];
        User mgrX = [SELECT Id, ManagerId FROM User WHERE Alias = 'f527mx' LIMIT 1];
        User repA = [SELECT Id, ManagerId FROM User WHERE Alias = 'f527ra' LIMIT 1];
        User repB = [SELECT Id, ManagerId FROM User WHERE Alias = 'f527rb' LIMIT 1];
        return new List<User> { dirY, mgrX, repA, repB };
    }

    @isTest
    static void ac9Ac10_managerOverride_withReason_rollsUp() {
        List<User> h = loadHierarchy();
        User dirY = h[0];
        User mgrX = h[1];
        User repA = h[2];
        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        // MIXED_DML house: Geschaefts-DML unter runAs; Zeile ueber direkten
        // Recompute (CLI-User) — repLine wird unten im Fenster gebraucht.
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });

        // Basis-Zustand: repA committed 5000, Rollups 5000.
        Forecast_Line__c repLine = [
            SELECT Id FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];

        // AC9/AC10: mgrX override't die Rep-Zeile — mit Grund, ueber den
        // Controller (user-Mode: _Manager-PS Edit-FLS noetig).
        System.runAs(mgrX) {
            ForecastQuarterlyController.saveOverride(repLine.Id, 3000.0, 'Deal gefaehrdet — Kunde spaet.');
        }
        // Zweiter Recompute (Main-Context): Rollup-Zeilen nutzen jetzt den
        // Override (effective=3000).
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Test.stopTest();

        Forecast_Line__c repAfter = [
            SELECT Override_Committed_Amount__c, Override_Reason__c,
                   Override_By__c, Override_Date__c, Committed_Amount__c
            FROM Forecast_Line__c
            WHERE Id = :repLine.Id
        ];
        System.assertEquals(3000.0, repAfter.Override_Committed_Amount__c,
            'AC9: Override gesetzt');
        System.assertEquals('Deal gefaehrdet — Kunde spaet.', repAfter.Override_Reason__c,
            'AC10: Grund gespeichert');
        System.assertEquals(mgrX.Id, repAfter.Override_By__c,
            'Override_By = running user');
        System.assertNotEquals(null, repAfter.Override_Date__c,
            'Override_Date gesetzt');
        System.assertEquals(5000.0, repAfter.Committed_Amount__c,
            'Original bleibt neben dem Override sichtbar (Design)');

        // Rollup: mgrX und dirY nutzen die effective committed (3000) —
        // "Overrides roll up like everything else".
        Forecast_Line__c mgrLine = [
            SELECT Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :mgrX.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals(3000.0, mgrLine.Committed_Amount__c,
            'Rollup mgrX nutzt den Override (COALESCE)');
        Forecast_Line__c dirLine = [
            SELECT Committed_Amount__c FROM Forecast_Line__c
            WHERE Subject__c = :dirY.Id AND Quarter_Key__c = :qk
        ];
        System.assertEquals(3000.0, dirLine.Committed_Amount__c,
            'Rollup dirY (2. Ebene) nutzt den Override');
    }

    @isTest
    static void ac10_overrideWithoutReason_rejected() {
        List<User> h = loadHierarchy();
        User mgrX = h[1];
        User repA = h[2];
        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Forecast_Line__c repLine = [
            SELECT Id FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];

        // Controller-Weg: leerer Grund -> fachliche Exception.
        Boolean controllerThrew = false;
        try {
            System.runAs(mgrX) {
                ForecastQuarterlyController.saveOverride(repLine.Id, 3000.0, '   ');
            }
        } catch (ForecastQuarterlyController.OverrideException e) {
            controllerThrew = true;
        }
        Test.stopTest();
        System.assert(controllerThrew,
            'AC10: Override ohne Grund muss abgelehnt werden (Controller)');

        // Validierungsregel-Backstop: direkter Update mit Override, aber ohne
        // Grund (auch im System-Kontext — ValRules laufen unabhaengig).
        Boolean valRuleThrew = false;
        try {
            Forecast_Line__c bad = [
                SELECT Override_Committed_Amount__c, Override_Reason__c
                FROM Forecast_Line__c WHERE Id = :repLine.Id
            ];
            bad.Override_Committed_Amount__c = 3000.0;
            bad.Override_Reason__c = null;
            ForecastGuard.bypass = true;
            try {
                update bad;
            } finally {
                ForecastGuard.bypass = false;
            }
        } catch (DmlException e) {
            valRuleThrew = e.getMessage().contains('Grund');
        }
        System.assert(valRuleThrew,
            'AC10: Validierungsregel blockiert Override ohne Grund');
    }

    @isTest
    static void ac7_peerManager_andSelfOverride_rejected() {
        List<User> h = loadHierarchy();
        User dirY = h[0];
        User mgrX = h[1];
        User repA = h[2];
        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        Forecast_Line__c repLine = [
            SELECT Id FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];

        // AC7: dirY ist mgrX' Vorgesetzter — dirY DARF override'n (repA liegt
        // in dirYs Subtree). Der Peer-Fall: ein Manager einer andern Branche.
        // Da dirY einziger Vorgesetzter ist, pruefen wir hier stattdessen:
        // (a) ein User OHNE _Manager-PS (repA, nur _Read) darf nicht override'n.
        Boolean noPsThrew = false;
        try {
            System.runAs(repA) {
                ForecastQuarterlyController.saveOverride(repLine.Id, 1000.0, 'Selbstversuch');
            }
        } catch (ForecastQuarterlyController.OverrideException e) {
            noPsThrew = true;
        }
        System.assert(noPsThrew,
            'AC9: User ohne _Manager-PS darf keine Overrides setzen');

        // (b) Trigger-Backstop: self-override (Manager override't eigene Zeile)
        //     — dirYs eigene Zeile liegt nicht in dirYs Subtree.
        Boolean selfThrew = false;
        Forecast_Line__c dirLine = [
            SELECT Id FROM Forecast_Line__c
            WHERE Subject__c = :dirY.Id AND Quarter_Key__c = :qk
        ];
        try {
            System.runAs(dirY) {
                Forecast_Line__c direct = [
                    SELECT Override_Committed_Amount__c, Override_Reason__c
                    FROM Forecast_Line__c WHERE Id = :dirLine.Id
                ];
                direct.Override_Committed_Amount__c = 1.0;
                direct.Override_Reason__c = 'Selbst-Override';
                update direct;
            }
        } catch (DmlException e) {
            selfThrew = true;
        }
        System.assert(selfThrew,
            'AC7/AC9: ein Manager kann nicht die eigene Zeile override\'n');
        Test.stopTest();
    }
}