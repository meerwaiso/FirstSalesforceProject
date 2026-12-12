/**
 * [SCRUM-527] ForecastFreezeBatch — friert ein QUARTAL ein (AC12): Snapshots
 * je Rep- UND Manager-Zeile mit Frozen_On__c = Quartalsende.
 *
 * PARAMETRIERT mit Quarter_Key (Design: "sonst sind AC12/AC14 in Test-Org
 * unbeweisbar" — der naechste echte Quartalsende ist 2026-12-31).
 *
 * Einmaliger Freeze: existieren fuer das Quartal schon Snapshots, ueberspringt
 * der Batch das Quartal (Existenz-Check in start()). Die Unique_Key__c-Upserts
 * (Subject|Type|Quarter|SNAP) sind die zweite Verteidigungslinie gegen
 * Duplikate bei parallel laufenden Laeufen.
 *
 * Shares beim Freeze (Design): Kette Read aufwaerts; Sales-Ops-Inhaber Edit
 * (Korrekturfaehigkeit, AC13).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
public without sharing class ForecastFreezeBatch
        implements Database.Batchable<SObject> {

    private final String quarterKey;

    public ForecastFreezeBatch(String quarterKey) {
        this.quarterKey = quarterKey;
    }

    /** Startet den Freeze fuer ein Quartal; gibt die Batch-Job-Id zurueck. */
    public static String freeze(String quarterKey) {
        return Database.executeBatch(new ForecastFreezeBatch(quarterKey), 200);
    }

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        // Einmaliger Freeze — Quartale mit bestehenden Snapshots ueberspringen.
        Integer existing = [
            SELECT COUNT() FROM Forecast_Snapshot__c
            WHERE Quarter_Key__c = :quarterKey
        ];
        if (existing > 0) {
            System.debug(LoggingLevel.INFO,
                    'SCRUM-527: ' + quarterKey + ' bereits eingefroren (' + existing
                    + ' Snapshots) — Batch ueberspringt das Quartal.');
            return Database.getQueryLocator(
                    'SELECT Id FROM Forecast_Line__c LIMIT 0',
                    AccessLevel.SYSTEM_MODE);
        }
        // House-Muster: bind-freier QueryLocator + SYSTEM_MODE (tmpVar1,
        // SCRUM-487/488); das Quartals-Filtering passiert in execute().
        return Database.getQueryLocator(
                'SELECT Id, Subject__c, Subject_Type__c, Quarter_Key__c, '
                + 'Won_Amount__c, Committed_Amount__c, Override_Committed_Amount__c, '
                + 'Best_Case_Amount__c, OwnerId '
                + 'FROM Forecast_Line__c', AccessLevel.SYSTEM_MODE);
    }

    public void execute(Database.BatchableContext ctx,
                        List<SObject> scope) {
        if (scope.isEmpty()) {
            return;
        }
        Integer year = Integer.valueOf(quarterKey.substringBefore('-'));
        Integer qn = Integer.valueOf(quarterKey.substringAfter('-Q'));
        Date frozenOn = ForecastGuard.quarterEnd(year, qn);

        List<Forecast_Snapshot__c> snaps = new List<Forecast_Snapshot__c>();
        for (SObject so : scope) {
            Forecast_Line__c l = (Forecast_Line__c) so;
            if (l.Quarter_Key__c != quarterKey) {
                continue; // bind-freier QueryLocator — Filter hier
            }
            snaps.add(new Forecast_Snapshot__c(
                Unique_Key__c = l.Subject__c + '|' + l.Subject_Type__c
                              + '|' + l.Quarter_Key__c + '|SNAP',
                Subject__c = l.Subject__c,
                Subject_Type__c = l.Subject_Type__c,
                Quarter_Key__c = l.Quarter_Key__c,
                Won_Amount__c = l.Won_Amount__c,
                // Erwartet MIT Override zum Stichtag (AC14-Vergleichsbasis).
                Committed_Effective__c = l.Override_Committed_Amount__c != null
                        ? l.Override_Committed_Amount__c
                        : l.Committed_Amount__c,
                Best_Case_Amount__c = l.Best_Case_Amount__c,
                Frozen_On__c = frozenOn,
                OwnerId = l.Subject__c
            ));
        }

        // Bypass: der Snapshot-Trigger sperrt Updates; ein Upsert kann auf
        // bestehende Zeilen treffen (Parallel-Lauf) — dann waere das ein
        // Update. Inserte sind vom Trigger nicht betroffen.
        ForecastGuard.bypass = true;
        try {
            Database.upsert(snaps, false);
        } finally {
            ForecastGuard.bypass = false;
        }

        grantSnapshotShares(snaps);
    }

    public void finish(Database.BatchableContext ctx) {
        System.debug(LoggingLevel.INFO,
                'SCRUM-527 Freeze Batch finished for ' + quarterKey);
    }

    /**
     * Shares zum Freeze-Zeitpunkt (Design): dieselben Grants wie die Lines —
     * Kette Read aufwaerts — plus Edit an alle Inhaber des SalesOps-PS.
     */
    @TestVisible
    private static void grantSnapshotShares(List<Forecast_Snapshot__c> snaps) {
        Set<Id> snapIds = new Set<Id>();
        for (Forecast_Snapshot__c s : snaps) {
            if (s.Id != null) {
                snapIds.add(s.Id);
            }
        }
        if (snapIds.isEmpty()) {
            return;
        }
        Map<Id, User> userMap = new Map<Id, User>([SELECT Id, ManagerId FROM User]);
        Set<Id> salesOps = new Set<Id>();
        for (PermissionSetAssignment psa : [
                SELECT AssigneeId FROM PermissionSetAssignment
                WHERE PermissionSet.Name = 'SCRUM527_SalesOps']) {
            salesOps.add(psa.AssigneeId);
        }
        // tmpVar1 (SCRUM-487/488): kein Collection-Bind — Snapshot-Share-
        // Tabelle ist klein, voller Scan + Memory-Filter.
        Set<String> existing = new Set<String>();
        for (Forecast_Snapshot__Share s : [
                SELECT ParentId, UserOrGroupId FROM Forecast_Snapshot__Share
                WHERE RowCause IN ('Manual', 'Forecast_Hierarchy__c')]) {
            if (snapIds.contains(s.ParentId)) {
                existing.add(s.ParentId + '|' + s.UserOrGroupId);
            }
        }
        List<Forecast_Snapshot__Share> toInsert = new List<Forecast_Snapshot__Share>();
        for (Forecast_Snapshot__c s : snaps) {
            if (s.Id == null) {
                continue;
            }
            Set<Id> targets = new Set<Id>(salesOps);
            for (Id a : ForecastGuard.ancestorsOf(s.Subject__c, userMap)) {
                targets.add(a);
            }
            for (Id t : targets) {
                String key = s.Id + '|' + t;
                if (existing.contains(key)) {
                    continue;
                }
                existing.add(key);
                toInsert.add(new Forecast_Snapshot__Share(
                    ParentId = s.Id,
                    UserOrGroupId = t,
                    RowCause = Schema.Forecast_Snapshot__Share.RowCause.Forecast_Hierarchy__c,
                    AccessLevel = salesOps.contains(t) ? 'Edit' : 'Read'
                ));
            }
        }
        if (!toInsert.isEmpty()) {
            // Apex-managed Sharing erfordert Modify All Data — API 67: User-Mode-Default.
            Database.insert(toInsert, false, System.AccessLevel.SYSTEM_MODE);
        }
    }
}