/**
 * [SCRUM-566] Trigger auf Ersatzteil__c — Nummer__c-Eindeutigkeit (AK1).
 * Fachlich vergebene Teilenummer: case-insensitive Check im Before-Insert/Update
 * (zusätzlich zum Unique-Index auf Nummer__c). Alle weiteren Logik liegt in
 * LagerBestandService (Rollup Letzte_Bewegung__c, Mindestmeldung AK7).
 */
trigger ErsatzteilTrigger on Ersatzteil__c (before insert, before update) {
    ErsatzteilHandler.checkNummerEindeutig(Trigger.new, Trigger.isUpdate);
}
