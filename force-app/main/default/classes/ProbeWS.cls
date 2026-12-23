public without sharing class ProbeWS {
    // Gleiche Sharing-Klasse wie der Controller, damit die Messung gilt
    public static String minimalQuery(Id reqId) {
        try {
            Referenzanfrage__c r = [SELECT Id, OwnerId, Status__c, Account__c
                                    FROM Referenzanfrage__c WHERE Id = :reqId LIMIT 1];
            return 'WS_MIN_OK=' + r.Status__c;
        } catch (Exception e) {
            return 'WS_MIN_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, Math.min(70, e.getMessage().length()));
        }
    }

    // Kontrast-Messung: mit-sharing-Klasse, gleicher Query-Pfad
    public static String minimalQueryShared(Id reqId) {
        try {
            Referenzanfrage__c r = [SELECT Id, OwnerId, Status__c, Account__c
                                    FROM Referenzanfrage__c WHERE Id = :reqId LIMIT 1];
            return 'SH_MIN_OK=' + r.Status__c;
        } catch (Exception e) {
            return 'SH_MIN_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, Math.min(60, e.getMessage().length()));
        }
    }

    public static String queryContact(Id accId, Id repId) {
        // Identische Relationship-SOQL wie ReferenzAnfrageController.getContactData
        List<Referenzanfrage__c> r = [
            SELECT Id, OwnerId, Status__c, Account__c,
                   Account__r.Name, Account__r.Ansprechpartner_Name__c,
                   Account__r.Ansprechpartner_Telefon__c, Account__r.Ansprechpartner_Email__c,
                   Account__r.Referenzart__c
            FROM Referenzanfrage__c WHERE Account__c = :accId LIMIT 1];
        return r.isEmpty() ? 'EMPTY' : ('NAME=' + r[0].Account__r.Ansprechpartner_Name__c);
    }
}
