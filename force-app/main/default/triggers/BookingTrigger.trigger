/**
 * [SCRUM-575] Duenner Trigger (Hausregel: ein Trigger pro Objekt, Logik im
 * Handler/Service). Vor-Events tragen die Buchungs-Guards; das after-update
 * Event startet die FIFO-Promotion bei Storno (UC: "as soon as somebody
 * cancels") und bei Kapazitaetserhoehung (AC3 "bigger room").
 *
 * PO-Ruling 1 (Kommentar 25217): Kapazitaets-SENNKUNG unter die Booked-Zahl
 * wird blockiert. Mechanik: addError ist in After-Triggern wirkungslos, der
 * Block-Guard laeuft deshalb im before update (gleiche Semantik: das Update
 * scheitert, niemand wird demotiert); das after update traegt die
 * Kapazitaets-ERHOEHUNG -> Promotion.
 */
trigger BookingTrigger on Booking__c (before insert, before update, after update) {
    if (Trigger.isBefore) {
        BookingHandler.enforceGuards(Trigger.new, Trigger.oldMap, Trigger.isUpdate);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        BookingHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
    }
}