public without sharing class ProbeWS {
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
