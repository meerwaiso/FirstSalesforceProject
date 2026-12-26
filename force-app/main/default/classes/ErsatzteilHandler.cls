/**
 * [SCRUM-566] Handler für ErsatzteilTrigger.
 */
public without sharing class ErsatzteilHandler {

    /**
     * AK1: Teilenummer case-insensitive eindeutig — gegen den Org-Bestand und
     * innerhalb des Batches. addError (kein Exception), damit der Nutzer jede
     * problematische Zeile einzeln sieht.
     */
    public static void checkNummerEindeutig(List<Ersatzteil__c> neue, Boolean isUpdate) {
        Set<String> submitted = new Set<String>();
        for (Ersatzteil__c t : neue) {
            if (String.isNotBlank(t.Nummer__c)) submitted.add(t.Nummer__c.trim().toLowerCase());
        }
        if (submitted.isEmpty()) return;

        Map<String, Id> existingByLower = new Map<String, Id>();
        for (Ersatzteil__c t : [SELECT Id, Nummer__c FROM Ersatzteil__c
                                WHERE Nummer__c IN :submitted]) {
            if (String.isNotBlank(t.Nummer__c)) {
                existingByLower.put(t.Nummer__c.trim().toLowerCase(), t.Id);
            }
        }
        Set<String> seenInBatch = new Set<String>();
        for (Ersatzteil__c t : neue) {
            if (String.isBlank(t.Nummer__c)) continue;
            String lower = t.Nummer__c.trim().toLowerCase();
            if (seenInBatch.contains(lower)) {
                t.addError('Teilenummer ' + t.Nummer__c + ' kommt in diesem Batch doppelt vor (case-insensitive).');
                continue;
            }
            seenInBatch.add(lower);
            Id existing = existingByLower.get(lower);
            if (existing != null && (!isUpdate || existing != t.Id)) {
                t.addError('Teilenummer ' + t.Nummer__c + ' ist bereits vergeben (case-insensitive).');
            }
        }
    }
}
