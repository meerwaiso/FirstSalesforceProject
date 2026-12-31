/**
 * [SCRUM-574] Shared Duplicate-Guard fuer die beiden Junction-Objekte
 * (Course_Trainer__c, Course_Device_Model__c). Salesforce hat keine
 * Unique-Constraint und eine Validierungsregel kann nicht queryen -
 * deshalb Apex (Design-ADR).
 *
 * Bulkification: eine konstante SOQL pro Aufruf (bestehende Paare der
 * betroffenen Koordination), Intra-Bulk-Dopplung via Set.
 *
 * Fehler via addError (gemessen: AuraHandledException wirft
 * LimitException ausserhalb VF/Aura-Kontext).
 */
public with sharing class CourseJunctionGuard {

    public static void checkTrainerPairs(List<Course_Trainer__c> newList,
                                         Map<Id, Course_Trainer__c> oldMap,
                                         Boolean isUpdate) {
        Set<Id> courseIds = new Set<Id>();
        Set<Id> trainerIds = new Set<Id>();
        for (Course_Trainer__c ct : newList) {
            // Pflicht durchgesetzt hier statt in Metadaten: User laesst kein
            // restrict/cascade zu, also kann required nicht gesetzt werden
            // (Haus-Pattern SCRUM-564).
            if (ct.Trainer__c == null) {
                ct.addError(
                    'SCRUM-574: Trainer is required on a Course Trainer approval.');
                continue;
            }
            courseIds.add(ct.Course__c);
            trainerIds.add(ct.Trainer__c);
        }
        Set<String> existing = new Set<String>();
        Set<Id> selfIds = new Set<Id>();
        for (Course_Trainer__c ct : newList) {
            selfIds.add(ct.Id);
        }
        for (Course_Trainer__c row : [
                SELECT Id, Course__c, Trainer__c
                FROM Course_Trainer__c
                WHERE Course__c IN :courseIds AND Trainer__c IN :trainerIds]) {
            if (!selfIds.contains(row.Id)) {
                existing.add(row.Course__c + '_' + row.Trainer__c);
            }
        }
        Set<String> batchPairs = new Set<String>();
        for (Course_Trainer__c ct : newList) {
            if (ct.Trainer__c == null) {
                continue; // bereits per addError markiert
            }
            String key = ct.Course__c + '_' + ct.Trainer__c;
            if (existing.contains(key) || !batchPairs.add(key)) {
                ct.addError(
                    'SCRUM-574: This trainer is already approved for this course.');
            }
        }
    }

    public static void checkDeviceModelPairs(List<Course_Device_Model__c> newList,
                                             Map<Id, Course_Device_Model__c> oldMap,
                                             Boolean isUpdate) {
        Set<Id> courseIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        for (Course_Device_Model__c cdm : newList) {
            // Pflicht durchgesetzt hier statt in Metadaten: Product2 laesst
            // kein restrict/cascade zu (Haus-Pattern SCRUM-564).
            if (cdm.Product__c == null) {
                cdm.addError(
                    'SCRUM-574: Device model is required on a Course Device Model.');
                continue;
            }
            courseIds.add(cdm.Course__c);
            productIds.add(cdm.Product__c);
        }
        Set<String> existing = new Set<String>();
        Set<Id> selfIds = new Set<Id>();
        for (Course_Device_Model__c cdm : newList) {
            selfIds.add(cdm.Id);
        }
        for (Course_Device_Model__c row : [
                SELECT Id, Course__c, Product__c
                FROM Course_Device_Model__c
                WHERE Course__c IN :courseIds AND Product__c IN :productIds]) {
            if (!selfIds.contains(row.Id)) {
                existing.add(row.Course__c + '_' + row.Product__c);
            }
        }
        Set<String> batchPairs = new Set<String>();
        for (Course_Device_Model__c cdm : newList) {
            if (cdm.Product__c == null) {
                continue; // bereits per addError markiert
            }
            String key = cdm.Course__c + '_' + cdm.Product__c;
            if (existing.contains(key) || !batchPairs.add(key)) {
                cdm.addError(
                    'SCRUM-574: This device model is already assigned to this course.');
            }
        }
    }
}