/**
 * [SCRUM-575] Kapazitaets-Guards auf Course_Date__c (PO-Ruling 1,
 * Kommentar 25217 + Design Enforcement).
 *
 * Ruling 1: "Capacity reduction below booked count: block. A date never
 * becomes overbooked and booked people are never silently demoted."
 * Mechanik: addError wirkt nur in before-Triggern (in after-Triggern ist
 * es ein No-op - die Zeile ist dann schon gespeichert). Der Block-Guard
 * laeuft deshalb im before update; das after update traegt die
 * Kapazitaetserhoehung -> Promotion (AC3 "bigger room"). Semantik ist
 * identisch zum gewuenschten Block: das Update scheitert, niemand wird
 * demotiert, Kleinraum meansst Stornos zuerst (company-initiated, per
 * SCRUM-576 kostet das niemanden).
 *
 * Bulkification: ein Aggregat pro Trigger-Event (Booked-Zaehlung),
 * keine SOQL in Schleifen.
 */
public without sharing class BookingCapacityGuard {

    /**
     * before update: neue Kapazitaet < Booked-Zahl -> addError.
     * Nur relevant wenn sich Capacity__c wirklich aendert (und senkt).
     */
    public static void enforceNoOverbook(List<Course_Date__c> newList,
                                         Map<Id, Course_Date__c> oldMap) {
        Set<Id> decreasedIds = new Set<Id>();
        Map<Id, Integer> newCapacity = new Map<Id, Integer>();
        for (Course_Date__c cd : newList) {
            Course_Date__c old = oldMap.get(cd.Id);
            if (old == null || old.Capacity__c == cd.Capacity__c) {
                continue;
            }
            Integer neu = cd.Capacity__c == null ? 0 : cd.Capacity__c.intValue();
            Integer alt = old.Capacity__c == null ? 0 : old.Capacity__c.intValue();
            if (neu < alt) {
                decreasedIds.add(cd.Id);
                newCapacity.put(cd.Id, neu);
            }
        }
        if (decreasedIds.isEmpty()) {
            return;
        }
        // Ein Aggregat fuer alle betroffenen Termine.
        // SYSTEM_MODE: der Kapazitaets-Editor (574-Management) hat kein
        // Booking__c-Zugriff - der Guard muss fuer ihn funktionieren.
        Map<Id, Integer> bookedByDate = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Course_Date__c, COUNT(Id) cnt
                FROM Booking__c
                WHERE Course_Date__c IN :decreasedIds AND Status__c = 'Booked'
                WITH SYSTEM_MODE
                GROUP BY Course_Date__c]) {
            bookedByDate.put((Id) r.get('Course_Date__c'), ((Integer) r.get('cnt')));
        }
        for (Course_Date__c cd : newList) {
            if (!decreasedIds.contains(cd.Id)) {
                continue;
            }
            Integer booked = bookedByDate.containsKey(cd.Id) ? bookedByDate.get(cd.Id) : 0;
            Integer neu = newCapacity.get(cd.Id);
            if (neu < booked) {
                cd.addError('SCRUM-575: Capacity (' + neu
                    + ') cannot be reduced below the booked count (' + booked
                    + '). Cancel bookings first.');
            }
        }
    }

    /**
     * after update: Kapazitaet ERHOEHT (und Termin zukuenftig) ->
     * Promotion fuer diesen Termin (AC3: "if we move the course to a
     * bigger room, several people move up together").
     * Vergangene Termine ueberspringt der Service selbst (582-Naht).
     */
    public static void handleCapacityIncrease(List<Course_Date__c> newList,
                                              Map<Id, Course_Date__c> oldMap) {
        Set<Id> increasedIds = new Set<Id>();
        for (Course_Date__c cd : newList) {
            Course_Date__c old = oldMap.get(cd.Id);
            if (old == null || old.Capacity__c == cd.Capacity__c) {
                continue;
            }
            Integer neu = cd.Capacity__c == null ? 0 : cd.Capacity__c.intValue();
            Integer alt = old.Capacity__c == null ? 0 : old.Capacity__c.intValue();
            if (neu > alt) {
                increasedIds.add(cd.Id);
            }
        }
        if (!increasedIds.isEmpty()) {
            BookingPromotionService.promote(increasedIds);
        }
    }
}