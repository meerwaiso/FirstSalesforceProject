/**
 * [SCRUM-574/575] Duenner Trigger (Hausregel: Logik im Handler, ein Trigger
 * pro Objekt). Before-Events tragen die Trainer-Guards G1-G4 (574,
 * CourseDateHandler - Fehler via addError, gemessen: AuraHandledException
 * wirft LimitException ausserhalb VF/Aura) plus den Kapazitaets-Block-Guard
 * (575, PO-Ruling 1: addError wirkt nur in before-Triggern). Das
 * after-update Event (575) startet die FIFO-Promotion bei
 * Kapazitaetserhoehung (AC3 "bigger room").
 */
trigger CourseDateTrigger on Course_Date__c (before insert, before update, after update) {
    if (Trigger.isBefore) {
        CourseDateHandler.enforceGuards(Trigger.new, Trigger.oldMap, Trigger.isUpdate);
        if (Trigger.isUpdate) {
            BookingCapacityGuard.enforceNoOverbook(Trigger.new, Trigger.oldMap);
        }
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        BookingCapacityGuard.handleCapacityIncrease(Trigger.new, Trigger.oldMap);
    }
}