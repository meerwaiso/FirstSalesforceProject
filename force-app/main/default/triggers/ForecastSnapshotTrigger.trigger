/**
 * [SCRUM-527] Guard auf Forecast_Snapshot__c (Design ADR-5):
 * Snapshots sind nach dem Freeze fuer JEEDEN unveraenderlich — einziger
 * Ausweg ist der ForecastCorrectionService mit ForecastGuard.bypass
 * (AC13; jede Korrektur erzeugt eine Forecast_Correction__c-Trail-Zeile).
 *
 * Loeschen: nie — auch nicht fuer bypass; der Trail referenziert die
 * Snapshots und das Quarter-Bild muss vollstaendig bleiben.
 *
 * Insert ist nicht guarded: der Freeze-Batch selbst erzeugt die Snapshots
 * (das Insert-Event IST der Freeze).
 *
 * @author developer-agent
 * @date 2026-12-11
 */
trigger ForecastSnapshotTrigger on Forecast_Snapshot__c (
        before insert, before update, before delete) {

    if (Trigger.isBefore && Trigger.isInsert) {
        for (Forecast_Snapshot__c s : Trigger.new) {
            if (s.Subject__c == null) {
                // Subject__c ist metadata-seitig NICHT required: Salesforce
                // verbietet required + deleteConstraint bei User-Lookups
                // (gemessen 2026-12-11) — Pflicht-Semantik hier erzwungen.
                s.addError('Subject__c ist Pflicht (SCRUM-527).');
            } else {
                // Sharing laeuft ueber Owner: Owner ist immer der Subject.
                s.OwnerId = s.Subject__c;
            }
        }
    }

    if (Trigger.isBefore && Trigger.isUpdate) {
        for (Forecast_Snapshot__c s : Trigger.new) {
            if (!ForecastGuard.bypass) {
                s.addError('Snapshots sind nach dem Freeze unveraenderlich. '
                         + 'Korrekturen laufen ueber den Sales-Ops-Pfad '
                         + '(SCRUM-527, AC13).');
            }
        }
    }

    if (Trigger.isBefore && Trigger.isDelete) {
        for (Forecast_Snapshot__c s : Trigger.old) {
            s.addError('Snapshots koennen nicht geloescht werden '
                     + '(SCRUM-527).');
        }
    }
}