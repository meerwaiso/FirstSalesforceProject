/**
 * [SCRUM-566] Trigger auf Reservierung__c (AK3/AK4).
 *
 * before insert: Unterdeckt-Kennzeichnung + Disponenten-Meldung (Service);
 *   Van-Grenze: Techniker darf nur für eigene Einsätze reservieren (Anwendungslogik).
 * after insert: Reserviert__c-Rollup + Teile_Vollstaendig__c-Pflege.
 * after update: Rollup bei Statuswechsel; Rueckruf-Warnung (AK6) bei neuer
 *   Reservierung fuer einen Einsatz mit offenem Rueckruf am Geraet.
 * after delete: Rollup neu berechnen.
 */
trigger ReservierungTrigger on Reservierung__c (before insert, after insert, after update, after delete) {
    if (Trigger.isBefore && Trigger.isInsert) {
        ReservierungHandler.vorInsert(Trigger.new);
    }
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            ReservierungHandler.nachInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            ReservierungHandler.nachUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            ReservierungHandler.nachDelete(Trigger.old);
        }
    }
}
