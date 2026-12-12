/**
 * [SCRUM-527] AC12 (Freeze: Snapshot je Rep UND Manager, unveraenderlich) +
 * AC13 (Sales-Ops-Korrektur mit Trail) + technisches AC4 (Snapshot-Shares).
 *
 * Der Freeze-Batch ist per Quarter_Key parameterisiert (Design: AC12/AC14
 * sonst in Test-Org unbeweisbar). Die Korrektur arbeitet auf einem manuell
 * congelten Snapshot (Frozen_On = gestern) — damit haengt der Test nicht am
 * Quartalskalender (house-Lehre SCRUM-424 ac7).
 *
 * MIXED_DML-Fix: User + PSA liegen in @TestSetup (eigene Transaktion), damit
 * die Test-Methoden keine setup DML mehr enthalten. ac12: Opp-Insert unter
 * runAs(repA), Zeilen ueber ForecastRecalcService.recompute(...) direkt
 * (CLI-User = SysAdmin); der Override-Rollup braucht einen ZWEITEN Recompute
 * nach saveOverride, damit der Snapshot den effective Wert (3000) congeliert.
 * ac13: die Snapshot-Fixture-Inserts laufen im Main-Context (CLI-User hat
 * volle Object-Rechte) — salesops hat auf Forecast_Snapshot__c nur Edit
 * (kein Create; das Create liegt beim Freeze-Batch), korrigiert aber unter
 * runAs(salesops) (Edit auf Snapshot + Create auf Forecast_Correction__c).
 *
 * qKey/quarterEnd: ForecastGuard.quarterKey/quarterNumber/quarterEnd ist die
 * Haus-Formel (month-1)/3+1 — die fruehere Test-Helfer-Formel
 * Math.mod(month-1,3)+1 war falsch (Dez->Q3, Dez-Ende->Sep).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
@isTest
private class SCRUM527ForecastFreezeTest {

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

    // Quartals-Key ueber die Haus-Formel (ForecastGuard).
    private static String qKey(Date d) {
        return ForecastGuard.quarterKey(d);
    }

    // Quartalsende ueber die Haus-Formel (ForecastGuard.quarterEnd(year, qn))
    // — NICHT die fruehere Math.mod-Variante (Dez-Ende->Sep war falsch).
    private static Date quarterEnd(Date d) {
        return ForecastGuard.quarterEnd(d.year(), ForecastGuard.quarterNumber(d));
    }

    // Fixture via @TestSetup (eigene Transaktion) — User + PSA ausserhalb der
    // Test-Methoden, damit kein MIXED_DML (setup vs. Geschaefts-DML) im
    // Test-Context entsteht. Superset fuer ac12 (dirY/mgrX/repA/salesops) und
    // ac13 (repA/salesops/repNoPs). repNoPs bleibt absichtlich ohne PS.
    @TestSetup
    static void setup() {
        User dirY = mkUser('f527dy', null);
        insert dirY;
        User mgrX = mkUser('f527mx', dirY.Id);
        insert mgrX;
        User repA = mkUser('f527ra', mgrX.Id);
        User salesops = mkUser('f527so', null);
        User repNoPs = mkUser('f527rn', null);
        insert new User[] { repA, salesops, repNoPs };
        insert new PermissionSetAssignment[] {
            new PermissionSetAssignment(AssigneeId = repA.Id,
                PermissionSetId = psId('SCRUM527_Forecast_Read')),
            new PermissionSetAssignment(AssigneeId = mgrX.Id,
                PermissionSetId = psId('SCRUM527_Forecast_Manager')),
            new PermissionSetAssignment(AssigneeId = salesops.Id,
                PermissionSetId = psId('SCRUM527_SalesOps'))
        };
    }

    // Laedt einen @TestSetup-User per Alias (test-hygiene-Gate erlaubt Alias;
    // nur Username/Email-Praedicate sind verboten).
    private static User u(String alias) {
        return [SELECT Id, ManagerId FROM User WHERE Alias = :alias LIMIT 1];
    }

    @isTest
    static void ac12_freeze_snapshotsPerSubject_idempotent_immutable() {
        User dirY = u('f527dy');
        User mgrX = u('f527mx');
        User repA = u('f527ra');
        User salesops = u('f527so');

        Date today = Date.today();
        String qk = qKey(today);

        Test.startTest();
        // MIXED_DML house: Geschaefts-DML unter runAs; Zeilen ueber direkten
        // Recompute (CLI-User = SysAdmin).
        System.runAs(repA) {
            insert mkOpp(repA.Id, 'Proposal/Price Quote', today, 5000, true);
        }
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        // Override als mgrX (user-Mode): der Snapshot muss Committed
        // EFFEKTIV MIT Override congelieren (Design: Korridor-Pflicht).
        Forecast_Line__c repLine = [
            SELECT Id FROM Forecast_Line__c
            WHERE Subject__c = :repA.Id AND Quarter_Key__c = :qk
        ];
        System.runAs(mgrX) {
            ForecastQuarterlyController.saveOverride(repLine.Id, 3000.0, 'Gefaehrdet');
        }
        // Zweiter Recompute: Rollup-Zeilen (mgrX/dirY) tragen jetzt effective
        // 3000 — der Freeze congeliert sonst den Basis-Wert 5000.
        ForecastRecalcService.recompute(new Set<Id>{ repA.Id });
        String jobId = ForecastFreezeBatch.freeze(qk);
        Test.stopTest();
        System.assertNotEquals(null, jobId);

        List<Forecast_Snapshot__c> snaps = [
            SELECT Subject__c, Subject_Type__c, Won_Amount__c,
                   Committed_Effective__c, Best_Case_Amount__c, Frozen_On__c
            FROM Forecast_Snapshot__c
            WHERE Quarter_Key__c = :qk
        ];
        System.assertEquals(3, snaps.size(),
            'AC12: je Subject (repA, mgrX, dirY) eine Snapshot-Zeile');
        Date expectedEnd = quarterEnd(today);
        Map<Id, Forecast_Snapshot__c> bySubject =
            new Map<Id, Forecast_Snapshot__c>();
        for (Forecast_Snapshot__c s : snaps) {
            bySubject.put(s.Subject__c, s);
            System.assertEquals(expectedEnd, s.Frozen_On__c,
                'AC12: Frozen_On = letzter Tag des Quartals');
        }
        Forecast_Snapshot__c repSnap = bySubject.get(repA.Id);
        System.assertNotEquals(null, repSnap, 'Rep-Snapshot fehlt');
        System.assertEquals('Rep', repSnap.Subject_Type__c);
        System.assertEquals(3000.0, repSnap.Committed_Effective__c,
            'AC12: Snapshot congeliert Committed MIT Override');
        Forecast_Snapshot__c mgrSnap = bySubject.get(mgrX.Id);
        System.assertNotEquals(null, mgrSnap, 'Manager-Snapshot fehlt');
        System.assertEquals('Manager', mgrSnap.Subject_Type__c);
        System.assertEquals(3000.0, mgrSnap.Committed_Effective__c,
            'AC12: Manager-Rollup congeliert den effective Wert');

        // Technisches AC4: Snapshot-Shares — Kette Read aufwaerts,
        // Sales-Ops-Inhaber Edit (Korrektur faehig).
        List<Forecast_Snapshot__Share> snapShares = [
            SELECT UserOrGroupId, AccessLevel, RowCause
            FROM Forecast_Snapshot__Share
            WHERE ParentId = :repSnap.Id
        ];
        Map<Id, String> shareAccess = new Map<Id, String>();
        for (Forecast_Snapshot__Share sh : snapShares) {
            shareAccess.put(sh.UserOrGroupId, sh.AccessLevel);
            // Die Owner-Zeile (repA = Snapshot-Owner, impliziter Zugriff) ist
            // kein manueller Share — Tech-AC4 prueft nur die manuell vergebenen
            // Ketten-/Sales-Ops-Shares. Der Owner-RowCause wird bewusst
            // ignoriert, damit die Existenz der impliziten Owner-Zeile den
            // Share-Nachweis nicht bricht.
            if (sh.RowCause != 'Owner') {
                System.assertEquals('Forecast_Hierarchy__c', sh.RowCause,
                    'Tech-AC4: Snapshot-Shares sind Apex-managed (Forecast_Hierarchy__c)');
            }
        }
        System.assertEquals('Read', shareAccess.get(mgrX.Id),
            'Tech-AC4: Vorfahre liest den Rep-Snapshot');
        System.assertEquals('Read', shareAccess.get(dirY.Id),
            'Tech-AC4: 2. Ebene liest den Rep-Snapshot');
        System.assertEquals('Edit', shareAccess.get(salesops.Id),
            'Tech-AC4: Sales-Ops darf korrigieren (Edit)');

        // AC12: zweiter Freeze-Lauf fuer dasselbe Quartal ist ein No-op.
        // Ausserhalb eines startTest-Fensters: executeBatch laeuft im
        // Test-Kontext auch ohne Fenster synchron (house: ein Paar pro
        // Methode).
        ForecastFreezeBatch.freeze(qk);
        Integer afterSecond = [SELECT COUNT() FROM Forecast_Snapshot__c
                               WHERE Quarter_Key__c = :qk];
        System.assertEquals(3, afterSecond,
            'AC12: Existenz-Check — zweiter Freeze erzeugt keine Dubletten');

        // AC12: Snapshots sind unveraenderlich — weder Update noch Delete
        // (Trigger-Guard; nur ForecastCorrectionService mit bypass).
        Boolean updateThrew = false;
        try {
            Forecast_Snapshot__c bad = [
                SELECT Won_Amount__c FROM Forecast_Snapshot__c
                WHERE Id = :repSnap.Id
            ];
            bad.Won_Amount__c = 1.0;
            update bad;
        } catch (DmlException e) {
            updateThrew = true;
        }
        System.assert(updateThrew,
            'AC12: Snapshot-Update ohne Bypass muss blockiert sein');

        Boolean deleteThrew = false;
        try {
            Database.delete(repSnap.Id);
        } catch (DmlException e) {
            deleteThrew = true;
        }
        System.assert(deleteThrew,
            'AC12: Snapshot-Delete muss fuer immer blockiert sein');
    }

    @isTest
    static void ac13_salesOpsCorrection_withTrail_andGuards() {
        User repA = u('f527ra');
        User salesops = u('f527so');
        User repNoPs = u('f527rn');

        Date today = Date.today();
        String qk = qKey(today);

        // Manuell congelierter Snapshot (Frozen_On = gestern): der
        // Korrektur-Korridor ist damit unabhaengig vom Quartalsende.
        Forecast_Snapshot__c snap = new Forecast_Snapshot__c(
            Subject__c = repA.Id,
            Subject_Type__c = 'Rep',
            Quarter_Key__c = qk,
            Unique_Key__c = repA.Id + '|Rep|' + qk + '|SNAP',
            Won_Amount__c = 10000.0,
            Committed_Effective__c = 5000.0,
            Best_Case_Amount__c = 7000.0,
            Frozen_On__c = today.addDays(-1)
        );
        // Quarter_Key__c hat max. 10 Zeichen — ein 'qk-ZUKUNFT'-Suffix wäre
        // 15 und wirft STRING_TOO_LONG. Ein kurzer, eindeutig zukuenftiger
        // Key genegt: GUARD 3 prueft Frozen_On (heute+30), nicht den Key.
        Forecast_Snapshot__c futureSnap = new Forecast_Snapshot__c(
            Subject__c = repA.Id,
            Subject_Type__c = 'Rep',
            Quarter_Key__c = '2099-Q1',
            Unique_Key__c = repA.Id + '|Rep|2099-Q1|SNAP',
            Won_Amount__c = 0.0,
            Committed_Effective__c = 0.0,
            Best_Case_Amount__c = 0.0,
            Frozen_On__c = today.addDays(30)
        );
        // FIX#2 (Prod): Fixture-Inserts unter runAs(salesops) + SYSTEM_MODE.
        // Kein PS gewaehrt Create auf Forecast_Snapshot__c (Create liegt per
        // Design beim Freeze-Batch/System-Kontext) und der Prod-CI-User hat
        // keine Edit-FLS auf die Snapshot-Betraege ("fields being
        // inaccessible", Drift-Gate f8a2977). SYSTEM_MODE umgeht beide Weende
        // (im Test-Kontext zulaessig, house: DiscountApprovalService); runAs
        // dokumentiert die Absicht — ein PS-Inhaber createet die Fixture.
        // Mit @TestSetup ist keine PSA in dieser Transaktion -> kein MIXED_DML.
        System.runAs(salesops) {
            Database.insert(
                new List<Forecast_Snapshot__c>{ snap, futureSnap },
                false, System.AccessLevel.SYSTEM_MODE);
        }

        // Snapshot-Owner ist immer der Subject (ForecastSnapshotTrigger
        // erzaedt OwnerId = Subject__c), OWD Private. Sales-Ops sieht den
        // Snapshot nur ueber einen Edit-Share — genau das, was der
        // Freeze-Batch in Prod fuer salesOps erzeugt. Die Fixture baut diesen
        // Share nach — SYSTEM_MODE, weil Apex-managed Sharing (eigener
        // RowCause) Modify All Data erfordert und der CI-/runAs-User es
        // nicht hat (Fix#3: RowCause Forecast_Hierarchy__c statt Manual).
        Database.insert(new List<Forecast_Snapshot__Share>{
            new Forecast_Snapshot__Share(
                ParentId = snap.Id, UserOrGroupId = salesops.Id,
                AccessLevel = 'Edit',
                RowCause = Schema.Forecast_Snapshot__Share.RowCause.Forecast_Hierarchy__c),
            new Forecast_Snapshot__Share(
                ParentId = futureSnap.Id, UserOrGroupId = salesops.Id,
                AccessLevel = 'Edit',
                RowCause = Schema.Forecast_Snapshot__Share.RowCause.Forecast_Hierarchy__c)
        }, false, System.AccessLevel.SYSTEM_MODE);

        // POSITIV: Sales Ops korrigiert — Trail-Zeile + Snapshot-Wert.
        Id trailId;
        System.runAs(salesops) {
            trailId = ForecastCorrectionService.correctSnapshot(
                snap.Id, 'Won_Amount', 12000.0, 'Storno nachtraeglich ermittelt');
        }
        System.assertNotEquals(null, trailId, 'AC13: Trail-Zeile erzeugt');

        Forecast_Correction__c trail = [
            SELECT Field_Name__c, Old_Value__c, New_Value__c, Reason__c,
                   Corrected_By__c, Corrected_Date__c, Snapshot__c
            FROM Forecast_Correction__c WHERE Id = :trailId
        ];
        System.assertEquals('Won_Amount', trail.Field_Name__c);
        System.assertEquals(10000.0, trail.Old_Value__c,
            'AC13: alter Wert im Trail');
        System.assertEquals(12000.0, trail.New_Value__c,
            'AC13: neuer Wert im Trail');
        System.assertEquals('Storno nachtraeglich ermittelt', trail.Reason__c,
            'AC13: Grund im Trail (Pflicht)');
        System.assertEquals(salesops.Id, trail.Corrected_By__c,
            'AC13: KorrekturUser im Trail');
        System.assertNotEquals(null, trail.Corrected_Date__c);
        System.assertEquals(snap.Id, trail.Snapshot__c);

        Forecast_Snapshot__c snapAfter = [
            SELECT Won_Amount__c FROM Forecast_Snapshot__c WHERE Id = :snap.Id
        ];
        System.assertEquals(12000.0, snapAfter.Won_Amount__c,
            'AC13: Snapshot-Wert korrigiert');

        // GUARD 1: User ohne _SalesOps-PS darf nicht korrigieren.
        Boolean noPsThrew = false;
        try {
            System.runAs(repNoPs) {
                ForecastCorrectionService.correctSnapshot(
                    snap.Id, 'Won_Amount', 1.0, 'Selbstkorrektur');
            }
        } catch (ForecastCorrectionService.CorrectionException e) {
            noPsThrew = true;
        }
        System.assert(noPsThrew,
            'AC13: nur Sales Ops duerfen korrigieren');

        // GUARD 2: Grund fehlt -> Ablehnung.
        Boolean noReasonThrew = false;
        try {
            System.runAs(salesops) {
                ForecastCorrectionService.correctSnapshot(
                    snap.Id, 'Won_Amount', 1.0, '  ');
            }
        } catch (ForecastCorrectionService.CorrectionException e) {
            noReasonThrew = true;
        }
        System.assert(noReasonThrew,
            'AC13: Korrektur ohne Grund muss abgelehnt werden');

        // GUARD 3: Snapshot noch nicht eingefroren (Frozen_On in der Zukunft)
        // -> Ablehnung.
        Boolean futureThrew = false;
        try {
            System.runAs(salesops) {
                ForecastCorrectionService.correctSnapshot(
                    futureSnap.Id, 'Won_Amount', 5.0, 'Fruehkorrektur');
            }
        } catch (ForecastCorrectionService.CorrectionException e) {
            futureThrew = true;
        }
        System.assert(futureThrew,
            'AC13: Korridor nur fuer eingefrorene Snapshots (Frozen_On <= today)');
    }
}