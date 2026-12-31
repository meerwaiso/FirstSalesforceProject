/**
 * [SCRUM-574] Duenner Trigger: Duplicate-Pair-Guard (Logik in
 * CourseJunctionGuard).
 */
trigger CourseDeviceModelTrigger on Course_Device_Model__c (before insert, before update) {
    CourseJunctionGuard.checkDeviceModelPairs(Trigger.new, Trigger.oldMap, Trigger.isUpdate);
}