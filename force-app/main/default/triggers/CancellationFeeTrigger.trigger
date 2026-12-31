/**
 * [SCRUM-576] Fee-Guards auf Cancellation_Fee__c (Design Enforcement).
 *
 * before update:
 *  - System-verwaltete Felder (Fee_Amount__c, Base_Price__c, Snapshot-
 *    felder, Remaining_Working_Days__c, Calculated_At__c, Booking__c,
 *    Course_Date__c, Cancellation_Reason__c): User-Aenderung -> addError
 *    (Haus-575-Requested_At__c-Pattern).
 *  - Waiver-Manager-Auto-Set: Waived__c flippt auf true und
 *    Waiver_Manager__c leer -> UserInfo.getUserId() (AC3).
 *  - Substitute-Guard: Substitute_Booking__c geaendert -> die verlinkte
 *    Buchung muss auf demselben Termin liegen wie die Fee, sonst addError.
 *
 * before insert: nichts User-facing (Anlage ist System-Pfad ueber
 * CancellationFeeService mit SYSTEM_MODE).
 *
 * Duenner Trigger (Hausregel): Logik im Handler, ein Trigger pro Objekt.
 */
trigger CancellationFeeTrigger on Cancellation_Fee__c (before insert, before update) {
    if (Trigger.isBefore && Trigger.isUpdate) {
        CancellationFeeHandler.enforceGuards(Trigger.new, Trigger.oldMap);
    }
}