/**
 * [SCRUM-576] Singleton-Guard fuer Training_Fee_Policy__c (Haus-509).
 * Kern-Methoden oeffentlich, damit der Test sie reacht; addError wirkt
 * nur im echten Trigger-Kontext (gemessen SCRUM-509) - der Test assertet
 * deshalb die DmlException des Inserts, nicht denaddError direkt.
 */
public without sharing class TrainingFeePolicyGuard {

    public static void rejectSecondPolicy(List<Training_Fee_Policy__c> newRecs) {
        for (Training_Fee_Policy__c p : newRecs) {
            p.addError('The training fee policy is a singleton (SCRUM-576): '
                + 'exactly one policy record may exist - edit the existing '
                + 'one instead.');
        }
    }

    public static void rejectDelete(List<Training_Fee_Policy__c> oldRecs) {
        for (Training_Fee_Policy__c p : oldRecs) {
            p.addError('The training fee policy record must exist (SCRUM-576): '
                + 'every cancellation calculation needs the policy.');
        }
    }
}