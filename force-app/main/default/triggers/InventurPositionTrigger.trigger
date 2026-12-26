/**
 * [SCRUM-566] Trigger auf Inventur_Position__c (AK9/D4).
 * before insert/update: System_Menge__c = Snapshot der aktuellen ZL-Menge zum
 * Erfassungszeitpunkt (wenn Gezaehlt__c gesetzt/geaendert wird).
 */
trigger InventurPositionTrigger on Inventur_Position__c (before insert, before update) {
    InventurHandler.snapshotSystemMenge(Trigger.new, Trigger.isUpdate, Trigger.oldMap);
}
