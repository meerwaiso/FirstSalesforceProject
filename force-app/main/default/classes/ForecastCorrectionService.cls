/**
 * [SCRUM-527] ForecastCorrectionService — der EINZIGE Schreibpfad nach dem
 * Freeze (AC13): Sales Ops korrigiert eine eingefrorene Snapshot-Zeile, jede
 * Korrektur erzeugt genau eine Forecast_Correction__c-Trail-Zeile.
 *
 * Guard-Ketten (Design):
 *   1. Running user haelt SCRUM527_SalesOps (PSA-Check ueber ForecastGuard),
 *   2. Snapshot ist eingefroren (Frozen_On__c <= today),
 *   3. Grund ist Pflicht.
 * Reihenfolge in EINER Transaktion: erst Trail, dann Snapshot-Update (mit
 * ForecastGuard.bypass — der einzige Nutzer des Bypass fuer Snapshots).
 *
 * Laeuft im USER-MODE (@AuraEnabled): die Sales-Ops-PS traegt Create auf
 * Forecast_Correction__c und Edit auf die drei Snapshot-Betraege — genau
 * deshalb existiert sie (Design: kein _System-PS noetig).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
public with sharing class ForecastCorrectionService {

    /** Fachliche Fehler — der LWC unterscheidet sie von Systemfehlern. */
    public class CorrectionException extends Exception {}

    private static final Set<String> CORRECTABLE_FIELDS = new Set<String>{
        'Won_Amount', 'Committed_Effective', 'Best_Case_Amount'
    };

    /**
     * Korrigiert EIN Feld eines eingefrorenen Snapshots.
     * (Design erlaubt bis zu 3 Korrekturen je Aufruf; der Trail ist pro Feld —
     * eine flache Signatur pro Korrektur hält die Aura-Serialisierung simpel
     * und erzeugt identisch eine Trail-Zeile je Feld. Im Handoff gemeldet.)
     *
     * @return die Id der Trail-Zeile
     */
    @AuraEnabled
    public static Id correctSnapshot(Id snapshotId, String fieldName,
                                     Decimal newValue, String reason) {
        // Guard 1: nur Sales Ops — Fähigkeit via FLS-Describe (Edit auf die
        // Snapshot-Beträge; s. Guard.canCorrectFrozen — kein PSA-Query noetig).
        if (!ForecastGuard.canCorrectFrozen()) {
            throw new CorrectionException(
                'Nur Sales Ops duerfen eingefrorene Quartale korrigieren.');
        }
        // Guard 2: korrigierbares Feld.
        if (fieldName == null || !CORRECTABLE_FIELDS.contains(fieldName)) {
            throw new CorrectionException('Unbekanntes Feld: ' + fieldName);
        }
        // Guard 3: Grund Pflicht (AC13).
        if (reason == null || reason.trim().length() == 0) {
            throw new CorrectionException(
                'Eine Korrektur braucht einen Grund (Reason).');
        }
        if (newValue == null) {
            throw new CorrectionException('Neuer Wert fehlt.');
        }

        // Guard 4: Snapshot existiert und ist eingefroren.
        List<Forecast_Snapshot__c> found = [
            SELECT Id, Won_Amount__c, Committed_Effective__c,
                   Best_Case_Amount__c, Frozen_On__c
            FROM Forecast_Snapshot__c
            WHERE Id = :snapshotId LIMIT 1
        ];
        if (found.isEmpty()) {
            throw new CorrectionException('Snapshot nicht gefunden: ' + snapshotId);
        }
        Forecast_Snapshot__c snap = found[0];
        if (snap.Frozen_On__c == null || snap.Frozen_On__c > Date.today()) {
            throw new CorrectionException(
                'Der Snapshot ist noch nicht eingefroren (Stichtag '
                + snap.Frozen_On__c + ').');
        }

        Decimal oldValue;
        if (fieldName == 'Won_Amount') {
            oldValue = snap.Won_Amount__c;
        } else if (fieldName == 'Committed_Effective') {
            oldValue = snap.Committed_Effective__c;
        } else {
            oldValue = snap.Best_Case_Amount__c;
        }

        // 1. TRAIL zuerst (Design: Reihenfolge in einer Transaktion).
        Forecast_Correction__c trail = new Forecast_Correction__c(
            Snapshot__c = snap.Id,
            Field_Name__c = fieldName,
            Old_Value__c = oldValue,
            New_Value__c = newValue,
            Reason__c = reason,
            Corrected_By__c = UserInfo.getUserId(),
            Corrected_Date__c = System.now()
        );
        insert trail;

        // 2. Snapshot-Update — einziger erlaubter Pfad, deshalb bypass.
        // SCRUM-459-Falle: `snap` cacheert alle vier geprueften Felder (drei
        // Betraege + Frozen_On__c) aus der Check-Query; `update snap` wuerde
        // sie ALLE zurueckschreiben und salesops braucht dann Edit-FLS auf
        // Frozen_On__c (das _SalesOps nicht hat). FRISCHES sObject mit nur dem
        // korrigierten Feld (+ Id) schreibt genau ein Feld.
        Forecast_Snapshot__c toUpdate;
        if (fieldName == 'Won_Amount') {
            toUpdate = new Forecast_Snapshot__c(Id = snap.Id, Won_Amount__c = newValue);
        } else if (fieldName == 'Committed_Effective') {
            toUpdate = new Forecast_Snapshot__c(Id = snap.Id, Committed_Effective__c = newValue);
        } else {
            toUpdate = new Forecast_Snapshot__c(Id = snap.Id, Best_Case_Amount__c = newValue);
        }
        ForecastGuard.bypass = true;
        try {
            update toUpdate;
        } finally {
            ForecastGuard.bypass = false;
        }

        // 3. Trail fuer alle Sales-Ops-Inhaber lesbar (Design).
        shareTrailWithSalesOps(trail.Id);

        return trail.Id;
    }

    /** Read-Shares der Trail-Zeile (RowCause Correction_Trail__c) an alle
     *  Inhaber des SalesOps-PS. */
    @TestVisible
    private static void shareTrailWithSalesOps(Id trailId) {
        List<Forecast_Correction__Share> shares =
                new List<Forecast_Correction__Share>();
        for (PermissionSetAssignment psa : [
                SELECT AssigneeId FROM PermissionSetAssignment
                WHERE PermissionSet.Name = 'SCRUM527_SalesOps']) {
            if (psa.AssigneeId == UserInfo.getUserId()) {
                continue; // Owner sieht seinen eigenen Trail
            }
            shares.add(new Forecast_Correction__Share(
                ParentId = trailId,
                UserOrGroupId = psa.AssigneeId,
                RowCause = Schema.Forecast_Correction__Share.RowCause.Correction_Trail__c,
                AccessLevel = 'Read'
            ));
        }
        if (!shares.isEmpty()) {
            // Apex-managed Sharing erfordert Modify All Data — der Sales-Ops-User
            // hat es nicht; API 67: DML laeuft im User-Mode-Default.
            Database.insert(shares, false, System.AccessLevel.SYSTEM_MODE);
        }
    }
}