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
            // SCRUM-577: Rebooking_Of__c system-verwaltet (nur die
            // Rebook-Engine setzt die Audit-Spur, beim INSERT; jede
            // spaetere User-Aenderung ist ein Faelschema-Verfalschungs-
            //vektor - Haus-576-SYSTEM_MANAGED-Muster).
            if (old.Rebooking_Of__c != b.Rebooking_Of__c) {
                b.addError('SCRUM-577: Rebooking_Of__c is system-managed and cannot be changed.');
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
     *
     * intra-Bulk-Lueck (gemessen 574 G3-Pattern): ein einzelner DML-Satz mit
     * mehr Buchungen als Plaetze sieht im Aggregat nur die DB-Zahl - die
     * Satzeigenen Plaetze werden deshalb lokal nachgezogen. Die Reihenfolge
     * innerhalb einer Charge ist egal (bei Before-Insert traegt jeder Satz
     * denselben Datetime.now()-Stempel); decisiv ist die DB-Zahl, die
     * zwischen getrennten DML-Saetzen die FIFO-Ordnung traegt.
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
        // SYSTEM_MODE (Haus 521 ADR-3): die Status-Entscheidung ist
        // System-Verhalten; der buchende Staff-User hat noetigenfalls kein
        // Course_Date__c-Read (575-PS grantet nur Booking__c). Row-Locks
        // wirken unabhaengig vom Modus. Syntax gemessen: WITH SYSTEM_MODE
        // vor FOR UPDATE (FOR UPDATE ist die letzte Klausel).
        List<Course_Date__c> locked = [
                SELECT Id, Capacity__c, Date__c
                FROM Course_Date__c
                WHERE Id IN :sorted
                WITH SYSTEM_MODE
                FOR UPDATE];
        Map<Id, Integer> bookedByDate = countBooked(dateIds);
        Map<Id, Integer> capacityByDate = new Map<Id, Integer>();
        for (Course_Date__c d : locked) {
            capacityByDate.put(d.Id, d.Capacity__c == null ? 0 : d.Capacity__c.intValue());
        }
        Map<Id, Integer> localUsed = new Map<Id, Integer>();
        for (Booking__c b : bookings) {
            if (b.Course_Date__c == null) {
                continue; // addError schon gesetzt
            }
            Integer capacity = capacityByDate.containsKey(b.Course_Date__c)
                    ? capacityByDate.get(b.Course_Date__c) : 0;
            Integer booked = bookedByDate.containsKey(b.Course_Date__c)
                    ? bookedByDate.get(b.Course_Date__c) : 0;
            Integer used = localUsed.containsKey(b.Course_Date__c)
                    ? localUsed.get(b.Course_Date__c) : 0;
            if (booked + used < capacity) {
                b.Status__c = 'Booked';
                localUsed.put(b.Course_Date__c, used + 1);
            } else {
                b.Status__c = 'Waiting';
            }
        }
    }

    /** Ein Aggregat fuer alle betroffenen Termine - nie SOQL in Schleifen. */
    private static Map<Id, Integer> countBooked(Set<Id> dateIds) {
        Map<Id, Integer> result = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Course_Date__c, COUNT(Id) cnt
                FROM Booking__c
                WHERE Course_Date__c IN :dateIds AND Status__c = 'Booked'
                WITH SYSTEM_MODE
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
        List<Booking__c> cancelled = new List<Booking__c>();
        for (Booking__c b : newList) {
            Booking__c old = oldMap.get(b.Id);
            if (old != null && old.Status__c != 'Cancelled'
                    && b.Status__c == 'Cancelled' && b.Course_Date__c != null) {
                datesWithCancellation.add(b.Course_Date__c);
                cancelled.add(b);
            }
        }
        if (!datesWithCancellation.isEmpty()
                && !DateCancellationService.isCancelling) {
            // SCRUM-577 Rekursions-Grenze: in einem viability-Kaskaden-
            // Lauf (isCancelling) ruht die Promotion - die Rebook-Engine
            // fuellt die Zieltermine selbst, parallele Promotion auf
            // ANDERE Termine waere ein Doppelschreibvektor.
            BookingPromotionService.promote(datesWithCancellation);
        }
        // SCRUM-576: Fee-Erzeugung fuer dieselben Transitionen (Design:
        // Promotion und Fee sind unabhaengige Reaktionen auf denselben
        // Uebergang; Cancelled ist terminal, keine Interaktion).
        if (!cancelled.isEmpty()) {
            CancellationFeeService.createFees(cancelled);
        }
    }
}