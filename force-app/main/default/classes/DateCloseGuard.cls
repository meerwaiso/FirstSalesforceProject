/**
 * [SCRUM-578] Guard fuer Course_Date__c.Results_Closed__c (577-Muster):
 * (a) Auf true setzbar nur durch die zugewiesene Trainer-Person
 *     (Trainer__c) oder die resolvierte Programm-Owner-Person
 *     (Program_Owner__c ?? Course.OwnerId);
 * (b) terminal: kein Zuruecksetzen auf false.
 * systemWrite laesst System-Pfade durch (582-Import setzt History-Termine
 * explizit zu). Verdrahtet im CourseDateTrigger (before update).
 *
 * @author developer-agent
 * @date 2026-12-31
 */
public with sharing class DateCloseGuard {

    @TestVisible public static Boolean systemWrite = false;

    public static void enforceGuards(List<Course_Date__c> newList,
                                     Map<Id, Course_Date__c> oldMap) {
        List<Course_Date__c> toCheck = new List<Course_Date__c>();
        Set<Id> checkIds = new Set<Id>();
        for (Course_Date__c cd : newList) {
            Course_Date__c old = oldMap.get(cd.Id);
            if (old == null) {
                continue;
            }
            if (old.Results_Closed__c != cd.Results_Closed__c
                    || old.Results_Closed__c) {
                toCheck.add(cd);
                checkIds.add(cd.Id);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }
        // EINE Query: Trainer + Owner-Aufloesung.
        Map<Id, Course_Date__c> fresh = new Map<Id, Course_Date__c>();
        for (Course_Date__c cd : [
                SELECT Id, Trainer__c, Course__c,
                       Course__r.Program_Owner__c, Course__r.OwnerId
                FROM Course_Date__c
                WHERE Id IN :checkIds
                WITH SYSTEM_MODE]) {
            fresh.put(cd.Id, cd);
        }
        for (Course_Date__c cd : newList) {
            Course_Date__c old = oldMap.get(cd.Id);
            if (old == null) {
                continue;
            }
            // (b) terminal: Cancelled-Logik lives in DateDecisionGuard;
            // hier nur der Close-Reset.
            if (old.Results_Closed__c && !cd.Results_Closed__c) {
                cd.addError('SCRUM-578: closing a course date is terminal - '
                    + 'it cannot be reopened.');
                continue;
            }
            if (systemWrite) {
                continue;
            }
            if (old.Results_Closed__c != cd.Results_Closed__c
                    && cd.Results_Closed__c) {
                // (a) Person-Gate: Trainer oder Owner-Person.
                Course_Date__c row = fresh.get(cd.Id);
                Id trainerId = row != null ? row.Trainer__c : null;
                Id resolvedOwner = row != null && row.Course__r != null
                    ? (row.Course__r.Program_Owner__c != null
                        ? row.Course__r.Program_Owner__c
                        : row.Course__r.OwnerId)
                    : null;
                Id userId = UserInfo.getUserId();
                Boolean allowed = (trainerId != null && trainerId == userId)
                    || (resolvedOwner != null && resolvedOwner == userId);
                if (!allowed) {
                    cd.addError('SCRUM-578: only the assigned trainer or the '
                        + 'programme owner may close the results of a date.');
                }
            }
        }
    }
}
