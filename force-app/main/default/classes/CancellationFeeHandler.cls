/**
 * [SCRUM-576] Guard-Logik fuer Cancellation_Fee__c (before update) und
 * Training_Fee_Policy__c (Singleton). Duenne Trigger, Logik hier (Haus-
 * regel ein Trigger pro Objekt).
 */
public without sharing class CancellationFeeHandler {

    /** System-verwaltete Felder: User-Aenderung -> addError. */
    private static final List<String> SYSTEM_MANAGED = new List<String>{
        'Fee_Amount__c', 'Base_Price__c',
        'Policy_Free_Threshold__c', 'Policy_Half_Threshold__c',
        'Policy_Half_Percent__c', 'Policy_Full_Percent__c',
        'Remaining_Working_Days__c', 'Calculated_At__c',
        'Booking__c', 'Course_Date__c', 'Cancellation_Reason__c'
    };

    public static void enforceGuards(List<Cancellation_Fee__c> newList,
                                     Map<Id, Cancellation_Fee__c> oldMap) {
        Set<Id> substituteChanged = new Set<Id>();
        for (Cancellation_Fee__c fee : newList) {
            Cancellation_Fee__c old = oldMap.get(fee.Id);
            if (old == null) {
                continue;
            }
            // 1) System-managed: jede Aenderung durch einen User blockieren.
            for (String f : SYSTEM_MANAGED) {
                if (fee.get(f) != old.get(f)) {
                    fee.addError('SCRUM-576: ' + f
                        + ' is system-managed and cannot be changed.');
                }
            }
            // 2) Waiver-Manager-Auto-Set (AC3): Waived flippt auf true,
            //    Manager leer -> aktueller User.
            if (fee.Waived__c && !old.Waived__c
                    && (fee.Waiver_Manager__c == null)) {
                fee.Waiver_Manager__c = UserInfo.getUserId();
            }
            // 3) Substitute-Guard: geaendert -> verlinkte Buchung muss auf
            //    demselben Termin liegen.
            if (fee.Substitute_Booking__c != null
                    && fee.Substitute_Booking__c != old.Substitute_Booking__c) {
                substituteChanged.add(fee.Id);
            }
        }
        if (!substituteChanged.isEmpty()) {
            enforceSubstituteSameDate(newList, substituteChanged);
        }
    }

    /**
     * Substitute-Guard: EINE Query fuer alle geaenderten Links; die
     * verlinkte Buchung muss auf dem Course_Date__c der Fee liegen.
     * Query laeuft ohne SYSTEM_MODE: wer den Link setzt, hat
     * Cancellation_Fee__c-Edit und Booking__c-Read (Staff-PSs).
     */
    private static void enforceSubstituteSameDate(
            List<Cancellation_Fee__c> newList, Set<Id> changedIds) {
        Map<Id, Id> substituteByFee = new Map<Id, Id>();
        Set<Id> substituteIds = new Set<Id>();
        Map<Id, Id> dateByFee = new Map<Id, Id>();
        for (Cancellation_Fee__c fee : newList) {
            if (changedIds.contains(fee.Id) && fee.Substitute_Booking__c != null) {
                substituteByFee.put(fee.Id, fee.Substitute_Booking__c);
                substituteIds.add(fee.Substitute_Booking__c);
                dateByFee.put(fee.Id, fee.Course_Date__c);
            }
        }
        Map<Id, Id> dateBySubstitute = new Map<Id, Id>();
        for (Booking__c b : [
                SELECT Id, Course_Date__c
                FROM Booking__c
                WHERE Id IN :substituteIds]) {
            dateBySubstitute.put(b.Id, b.Course_Date__c);
        }
        for (Cancellation_Fee__c fee : newList) {
            if (!substituteByFee.containsKey(fee.Id)) {
                continue;
            }
            Id subDate = dateBySubstitute.get(substituteByFee.get(fee.Id));
            if (subDate != dateByFee.get(fee.Id)) {
                fee.addError('SCRUM-576: the substitute booking must be on '
                    + 'the same course date as the fee.');
            }
        }
    }
}