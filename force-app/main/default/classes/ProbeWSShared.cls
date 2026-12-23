public with sharing class ProbeWSShared {
    public static String minimalQueryShared(Id reqId) {
        try {
            Referenzanfrage__c r = [SELECT Id, OwnerId, Status__c, Account__c
                                    FROM Referenzanfrage__c WHERE Id = :reqId LIMIT 1];
            return 'SH_MIN_OK=' + r.Status__c;
        } catch (Exception e) {
            return 'SH_MIN_ERR=' + e.getTypeName() + ':' + e.getMessage().substring(0, Math.min(60, e.getMessage().length()));
        }
    }
}
