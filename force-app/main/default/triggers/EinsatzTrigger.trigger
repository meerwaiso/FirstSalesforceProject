/**
 * SCRUM-565: Trigger auf Einsatz__c - eine Trigger-Datei pro Objekt (Haus-Regel,
 * siehe AbsenceSyncTrigger). Alle Logik liegt in EinsatzHandler.
 *
 * before insert: Owner-Default (Techniker), SLA-Endtermin (D5), Status-Default,
 *   Planungs-Gates a-d/f (auch beim Insert: "nicht einmal versehentlich" - PO).
 * before update: Gate e (Abgeschlossen unveraenderlich, D7) + Gates a-d/f.
 * after insert: Sharing-Sync (Vertrieb) + Case-Rollup.
 * after update: Historie, Folge-Einsatz (D13), Fallbesitzer-Info, Rollup, Sharing.
 * after delete: Rollup neu berechnen (Delete ist per PS ueall gesperrt -
 *   Absage ist der Loesch-Ersatz; der Zweig existiert fuer CI-Sicherheit).
 *
 * System-Schreibpfade (Replan-Queueable, SLA-Batch) setzen
 * EinsatzHandler.suppressPlanungGuards um die Planungs-Gates - fuer Mechanismus-
 * Writes gelten sie nicht (Design: "Rekursionsschutz ueber statisches Boolean").
 */
trigger EinsatzTrigger on Einsatz__c (
    before insert, before update, before delete, after insert, after update, after delete) {

    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            EinsatzHandler.beforeInsert(Trigger.new);
        } else if (Trigger.isDelete) {
            // Guard "Loeschen nur als Absage": die PS haben allowDelete=true
            // (Plattform-Zwang hinter modifyAllRecords, gemessen 25.12.),
            // deshalb blockt der Trigger das Loeschen aktiver Saetze.
            EinsatzHandler.beforeDelete(Trigger.old);
        } else {
            EinsatzHandler.beforeUpdate(Trigger.new, Trigger.oldMap);
        }
    }
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            EinsatzHandler.afterInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            EinsatzHandler.afterUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            EinsatzHandler.afterDelete(Trigger.old);
        }
    }
}
