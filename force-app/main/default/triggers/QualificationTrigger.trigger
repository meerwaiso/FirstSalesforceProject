/**
 * [SCRUM-580] Duenner Trigger fuer Qualification__c (Hausregel: ein
 * Trigger pro Objekt, Logik im Guard/Service). Before update traegt den
 * System-verwaltet-Guard fuer Expiration_Reminded__c.
 */
trigger QualificationTrigger on Qualification__c (before update) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        QualificationGuard.enforceSystemManaged(Trigger.new, Trigger.oldMap);
    }
}