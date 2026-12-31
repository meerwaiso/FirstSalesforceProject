/**
 * [SCRUM-574] Duenner Trigger: Duplicate-Pair-Guard (Logik in
 * CourseJunctionGuard).
 */
trigger CourseTrainerTrigger on Course_Trainer__c (before insert, before update) {
    CourseJunctionGuard.checkTrainerPairs(Trigger.new, Trigger.oldMap, Trigger.isUpdate);
}