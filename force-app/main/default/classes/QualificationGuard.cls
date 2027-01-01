/**
 * [SCRUM-580] Guard fuer Qualification__c.Expiration_Reminded__c
 * (system-verwaltet, Haus-578-Muster): User-Aenderungen werden per
 * addError abgelehnt; der Expiration-Batch ist der einzige Schreiber
 * (SYSTEM_MODE + Static-Flag, Haus-576/577-Muster).
 *
 * @author developer-agent
 * @date 2027-01-01
 */
public with sharing class QualificationGuard {

    @TestVisible public static Boolean systemWrite = false;

    public static void enforceSystemManaged(List<Qualification__c> newList,
                                            Map<Id, Qualification__c> oldMap) {
        if (systemWrite) {
            return;
        }
        for (Qualification__c q : newList) {
            Qualification__c old = q.Id == null ? null : oldMap.get(q.Id);
            if (old == null) {
                continue;
            }
            if (old.Expiration_Reminded__c != q.Expiration_Reminded__c) {
                q.addError('SCRUM-580: Expiration_Reminded__c is '
                    + 'system-managed and cannot be changed.');
            }
        }
    }
}
