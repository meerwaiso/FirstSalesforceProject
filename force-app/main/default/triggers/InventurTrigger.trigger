/**
 * [SCRUM-566] Trigger auf Inventur__c (AK9/D4).
 *
 * before update: Status-Guard — nur Holder des PS SCRUM566_Serviceleitung duerfen
 *   'Freigegeben' setzen (Bestätigung der Serviceleitung).
 * after update Status -> Freigegeben: fuer jede Position mit Differenz != 0 und
 *   Korrektur_Gebucht__c = false eine Inventur_Korrektur-Bewegung buchen
 *   (LagerBestandService, FOR UPDATE, nie unter null); dann Status -> Abgeschlossen.
 *   D4: Die Korrektur wirkt auf die DANN aktuelle Menge; System_Menge__c ist ein
 *   Snapshot zum Erfassungszeitpunkt — Bewegungen zwischen Erfassung und
 *   Bestätigung führen zu keiner falschen Korrektur (Differenz bleibt auf das
 *   Gezählte bezogen).
 */
trigger InventurTrigger on Inventur__c (before update, after update) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        InventurHandler.checkStatusGuard(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        InventurHandler.nachFreigabe(Trigger.new, Trigger.oldMap);
    }
}
