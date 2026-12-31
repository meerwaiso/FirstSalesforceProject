/**
 * [SCRUM-574/575/577/578] Duenner Trigger (Hausregel: Logik im Handler, ein
 * Trigger pro Objekt). Before-Events tragen die Trainer-Guards G1-G4 (574,
 * CourseDateHandler - Fehler via addError, gemessen: AuraHandledException
 * wirft LimitException ausserhalb VF/Aura) plus den Kapazitaets-Block-Guard
 * (575, PO-Ruling 1: addError wirkt nur in before-Triggern) plus den
 * Decision-Guard (577, DateDecisionGuard: Owner-Gate, terminal, Marker
 * system-verwaltet). Das after-update Event (575) startet die
 * FIFO-Promotion bei Kapazitaetserhoehung; das after-update Event (577)
 * startet die Absage-Kaskade bei Decision-Transition nach Cancelled.
 */
trigger CourseDateTrigger on Course_Date__c (before insert, before update, after update) {
    if (Trigger.isBefore) {
        CourseDateHandler.enforceGuards(Trigger.new, Trigger.oldMap, Trigger.isUpdate);
        if (Trigger.isUpdate) {
            BookingCapacityGuard.enforceNoOverbook(Trigger.new, Trigger.oldMap);
            DateDecisionGuard.enforceGuards(Trigger.new, Trigger.oldMap);
            // SCRUM-578: Close-Gate (Results_Closed__c nur durch Trainer/
            // Owner-Person, terminal) - vor dem Decision-Guard, damit
            // beide unabhaengig addError tragen koennen.
            DateCloseGuard.enforceGuards(Trigger.new, Trigger.oldMap);
        }
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        BookingCapacityGuard.handleCapacityIncrease(Trigger.new, Trigger.oldMap);
        // SCRUM-577: viability-Absage-Kaskade (nur Transition NACH
        // Cancelled - Rekursions-Grenze wie 575; cancelled ist terminal,
        // ein zweiter Durchlauf ist per Guard unmöglich).
        for (Course_Date__c cd : Trigger.new) {
            Course_Date__c old = Trigger.oldMap.get(cd.Id);
            if (old != null && old.Decision__c != 'Cancelled'
                    && cd.Decision__c == 'Cancelled') {
                DateCancellationService.cascade(cd.Course__c, cd.Id);
            }
        }
    }
}