/**
 * [SCRUM-576] Policy-Singleton-Guard auf Training_Fee_Policy__c
 * (Haus-509-Pattern, DiscountApprovalConfigGuard-Vorbild).
 *
 * before insert: zweiter Datensatz -> addError (Singleton-Zwang).
 * before delete: Loeschung -> addError ("the policy record must exist" -
 * jede Storno-Kalkulation braucht die Policy; der Service ueberspringt
 * Fees ohne Policy nur als Not-Logpfad).
 *
 * Test-Hinweis (Design): KEIN Test.isRunningTest()-Skip - die Fixtur
 * seedt genau EINE Policy pro Test-Transaction (@testSetup), der
 * Singleton-Test erzeugt die zweite Absicht halber und assertet die
 * DmlException; so werden alle Trigger-Zeilen real gecedt (Haus-509
 *Lesson: Zeilen hinter Test.isRunningTest() sind nie coverbar).
 */
trigger TrainingFeePolicyTrigger on Training_Fee_Policy__c (before insert, before delete) {
    if (Trigger.isBefore && Trigger.isInsert) {
        Integer existing = [SELECT COUNT() FROM Training_Fee_Policy__c];
        if (existing > 0) {
            TrainingFeePolicyGuard.rejectSecondPolicy(Trigger.new);
        }
    }
    if (Trigger.isBefore && Trigger.isDelete) {
        TrainingFeePolicyGuard.rejectDelete(Trigger.old);
    }
}