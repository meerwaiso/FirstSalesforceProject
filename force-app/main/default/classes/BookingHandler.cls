/**
 * [SCRUM-575] Guards fuer Booking__c (Design docs/SCRUM-575-design.md).
 *
 * before insert:
 *  - Contact__c null -> addError (required=false in Metadaten, weil nur auf
 *    nicht-pflichtfeldern ein fieldPermissions-Entry deploybar ist -
 *    SCRUM-505-Messung; das Feld IST das PII-Gate).
 *  - Requested_At__c leer -> Datetime.now() (system-gesetzt, FIFO-Feld).
 *  - Status-Entscheidung unter Zeilen-Lock (Haus 566): Termin-Zeilen
 *    FOR UPDATE sortiert nach Id, Booked-Zaehl aggregat, frei = Kapazitaet
 *    - Booked -> Booked sonsten Waiting.
 *  - Migration-Naht (582): ein explizit gesetzter Status wird respektiert,
 *    nicht neu gerechnet; vergangene Termine unterdruecken sonst nichts am
 *    Status (Historie behaelt ihren echten Status).
 *
 * before update:
 *  - Requested_At__c geaendert -> addError (system-managed).
 *  - Waiting -> Booked ausserhalb eines Promotion-Laufs -> addError
 *    (static isPromoting-Flag, Haus LagerBestandService) - Ueberbuchungvektor.
 *  - Course_Date__c geaendert -> Status auf dem neuen Termin neu rechnen
 *    (gleicher Lock-Pfad).
 *  - Storno (-> Cancelled) fuer Staff erlaubt.
 *
 * after update (Rekursions-Grenze):
 *  - nur Transitionen NACH Cancelled (old != Cancelled, new = Cancelled)
 *    -> Promotion. Ein Promotion-Schreibzug (Waiting -> Booked) triggert
 *    nie wieder Promotion: die Transitionsmenge ist die Grenze, kein
 *    Static-Flag fuer den Trigger-Wiedereintritt noetig.
 *
 * Bulkification: konstante SOQL pro Trigger-Event (Lock, Booked-Aggregat,
 * Warteliste), keine SOQL in Schleifen, ein DML-Zug.
 */
public without sharing class BookingHandler {

    public static void enforceGuards(List<Booking__c> newList,
                                     Map<Id, Booking__c> oldMap,
                                     Boolean isUpdate) {
        if (!isUpdate) {
            handleInsert(newList);
        } else {
            handleUpdate(newList, oldMap);
        }
    }

    private static void handleInsert(List<Booking__c> newList) {
        // PII-Gate + System-Zeitstempel pro Datensatz.
        for (Booking__c b : newList) {
            if (b.Contact__c == null) {
                b.addError('SCRUM-575: Contact is required on a booking.');
            }
            if (b.Requested_At__c == null) {
                b.Requested_At__c = Datetime.now();
            }
        }
        // Migration-Naht (582): explizit gesetzter Status wird respektiert.
        List<Booking__c> toCompute = new List<Booking__c>();
        for (Booking__c b : newList) {
            if (b.Status__c == null) {
                toCompute.add(b);
            }
        }
        if (toCompute.isEmpty()) {
            return;
        }
        assignStatusUnderLock(toCompute);
    }

    private static void handleUpdate(List<Booking__c> newList,
                                     Map<Id, Booking__c> oldMap) {
        for (Booking__c b : newList) {
            Booking__c old = oldMap.get(b.Id);
            if (old == null) {
                continue;
            }
            if (old.Requested_At__c != b.Requested_At__c) {
                b.addError('SCRUM-575: Requested_At__c is system-managed and cannot be changed.');
            }
            if (old.Status__c == 'Waiting' && b.Status__c == 'Booked'
                    && !BookingPromotionService.isPromoting) {
                b.addError('SCRUM-575: A waiting booking can only be promoted by the system.');
            }
            if (b.Contact__c == null) {
                b.addError('SCRUM-575: Contact is required on a booking.');
            }
        }
        // Termin gewechselt -> Status auf dem neuen Termin neu rechnen
        // (gleicher Lock-Pfad wie beim Insert).
        List<Booking__c> toRecompute = new List<Booking__c>();
        for (Booking__c b : newList) {
            Booking__c old = oldMap.get(b.Id);
            if (old != null && b.Status__c != 'Cancelled'
                    && old.Course_Date__c != b.Course_Date__c) {
                toRecompute.add(b);
            }
        }
        if (!toRecompute.isEmpty()) {
            assignStatusUnderLock(toRecompute);
        }
    }

    /**
     * Status-Entscheidung unter Zeilen-Lock (Haus 566-Pattern):
     * Termin-Zeilen FOR UPDATE, Lock-Reihenfolge sortiert nach Id
     * (Deadlock-Minimierung), dann ein Aggregat fuer die Booked-Zahlung.
     * Zwei gleichzeitige Buchungen der letzten Place serialisieren sich auf
     * der Termin-Zeile: die zweite Transaktion zaehlt die gebuchte Platzierung
     * der ersten und landet auf Waiting.
     */
    private static void assignStatusUnderLock(List<Booking__c> bookings) {
        Set<Id> dateIds = new Set<Id>();
        for (Booking__c b : bookings) {
            if (b.Course_Date__c != null) {
                dateIds.add(b.Course_Date__c);
            }
        }
        if (dateIds.isEmpty()) {
            return;
        }
        List<Id> sorted = new List<Id>(dateIds);
        sorted.sort();
        List<Course_Date__c> locked = [
                SELECT Id, Capacity__c, Date__c
                FROM Course_Date__c
                WHERE Id IN :sorted
                FOR UPDATE];
        Map<Id, Integer> bookedByDate = countBooked(dateIds);
        for (Booking__c b : bookings) {
            if (b.Course_Date__c == null) {
                continue; // addError schon gesetzt
            }
            Integer capacity = capacityOf(locked, b.Course_Date__c);
            Integer booked = bookedByDate.containsKey(b.Course_Date__c)
                    ? bookedByDate.get(b.Course_Date__c) : 0;
            b.Status__c = (booked < capacity) ? 'Booked' : 'Waiting';
        }
    }

    private static Integer capacityOf(List<Course_Date__c> locked, Id dateId) {
        for (Course_Date__c d : locked) {
            if (d.Id == dateId) {
                return d.Capacity__c == null ? 0 : d.Capacity__c.intValue();
            }
        }
        return 0;
    }

    /** Ein Aggregat fuer alle betroffenen Termine - nie SOQL in Schleifen. */
    private static Map<Id, Integer> countBooked(Set<Id> dateIds) {
        Map<Id, Integer> result = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Course_Date__c, COUNT(Id) cnt
                FROM Booking__c
                WHERE Course_Date__c IN :dateIds AND Status__c = 'Booked'
                GROUP BY Course_Date__c]) {
            result.put((Id) r.get('Course_Date__c'), ((Integer) r.get('cnt')));
        }
        return result;
    }

    /**
     * after update: Rekursions-Grenze = die Transitionsmenge. Nur Storni
     * (old != Cancelled, new = Cancelled) starte[n] Promotion; ein
     * Promotion-Schreibzug (Waiting -> Booked) triggert nie wieder.
     */
    public static void handleAfterUpdate(List<Booking__c> newList,
                                         Map<Id, Booking__c> oldMap) {
        Set<Id> datesWithCancellation = new Set<Id>();
        for (Booking__c b : newList) {
            Booking__c old = oldMap.get(b.Id);
            if (old != null && old.Status__c != 'Cancelled'
                    && b.Status__c == 'Cancelled' && b.Course_Date__c != null) {
                datesWithCancellation.add(b.Course_Date__c);
            }
        }
        if (!datesWithCancellation.isEmpty()) {
            BookingPromotionService.promote(datesWithCancellation);
        }
    }
}