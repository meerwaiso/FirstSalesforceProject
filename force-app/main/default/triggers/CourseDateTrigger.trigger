/**
 * [SCRUM-574] Duenner Trigger (Hausregel: Logik im Handler, ein Trigger
 * pro Objekt). Before-Events tragen die Trainer-Guards G1-G4; die
 * Exception kommt aus CourseDateHandler (AuraHandledException, Haus 457).
 */
trigger CourseDateTrigger on Course_Date__c (before insert, before update) {
    CourseDateHandler.enforceGuards(Trigger.new, Trigger.oldMap, Trigger.isUpdate);
}