/**
 * [SCRUM-575] FIFO-Promotion-Service (Design docs/SCRUM-575-design.md).
 *
 * Concurrency (AC4): Haus-Pattern SCRUM-566 (LagerBestandService) -
 * Termin-Zeilen zuerst mit SELECT ... FOR UPDATE sperren (Lock-Reihenfolge
 * sortiert nach Id, Deadlock-Minimierung), dann neu zaehlen. Zwei
 * gleichzeitige Buchungen der letzten Place serialisieren sich auf der
 * Termin-Zeile. Ehrliche Grenze: Apex-Tests laufen in EINER Transaktion -
 * die sequentielle Saettigung ist testbar, ein echter Zwei-Session-Race ist
 * Plattform-Lock-Verhalten (Design ADR 1).
 *
 * Aufrufpfade:
 *  - BookingTrigger after update: Storno (Transition nach Cancelled).
 *  - CourseDateTrigger after update: Kapazitaetserhoehung (AC3 "bigger
 *    room") fuer zukuenftige Termine.
 *  - Promotion-Schreibzuege laufen mit isPromoting-Flag (Haus 566 static
 *    flag), damit der Guard "Waiting -> Booked nur System" nicht zugreift.
 *
 * 582-Migrations-Naht: vergangene Termine (Date__c < TODAY) werden
 * uebersprungen - keine Promotion, keine Meldungen fuer Historie.
 *
 * Governor: konstante SOQL pro Aufruf (Lock, Booked-Aggregat, Warteliste,
 * Notifier-Ziele), keine SOQL in Schleifen, EIN DML-Zug.
 */
public without sharing class BookingPromotionService {

    /** Vom Handler/Trigger gesetzt: System-Promotion-Darf Waiting -> Booked schreiben. */
    public static Boolean isPromoting = false;

    public static void promote(Set<Id> dateIds) {
        if (dateIds == null || dateIds.isEmpty()) {
            return;
        }
        // Lock-Reihenfolge deterministisch (Haus 566: Id-Aufzaehlung ist unstabil).
        List<Id> sorted = new List<Id>(dateIds);
        sorted.sort();

        // Q1: Zeilen sperren (FOR UPDATE) - Serialisierungspunkt.
        List<Course_Date__c> locked = [
                SELECT Id, Capacity__c, Date__c
                FROM Course_Date__c
                WHERE Id IN :sorted
                FOR UPDATE];

        // 582-Naht + AC4-Grenze: keine Promotion fuer vergangene Termine.
        Date heute = Date.today();
        Set<Id> validDateIds = new Set<Id>();
        Map<Id, Integer> capacityByDate = new Map<Id, Integer>();
        Map<Id, String> dateLabelByDate = new Map<Id, String>();
        for (Course_Date__c d : locked) {
            if (d.Date__c != null && d.Date__c >= heute) {
                validDateIds.add(d.Id);
                capacityByDate.put(d.Id, d.Capacity__c == null ? 0 : d.Capacity__c.intValue());
                dateLabelByDate.put(d.Id, String.valueOf(d.Date__c));
            }
        }
        if (validDateIds.isEmpty()) {
            return;
        }

        // Q2: Booked-Aggregat (ein Query fuer alle Termine - nie in Schleife).
        Map<Id, Integer> bookedByDate = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Course_Date__c, COUNT(Id) cnt
                FROM Booking__c
                WHERE Course_Date__c IN :validDateIds AND Status__c = 'Booked'
                GROUP BY Course_Date__c]) {
            bookedByDate.put((Id) r.get('Course_Date__c'), ((Integer) r.get('cnt')));
        }

        // Q3: Warteliste in FIFO-Reihenfolge (frueheste Anfrage zuerst,
        // Tie-Break Id - nie "neuests", Haus-SCRUM-476-Lektion).
        List<Booking__c> waiting = [
                SELECT Id, Course_Date__c, CreatedById, Contact__c
                FROM Booking__c
                WHERE Course_Date__c IN :validDateIds AND Status__c = 'Waiting'
                ORDER BY Requested_At__c ASC, Id ASC];
        if (waiting.isEmpty()) {
            return;
        }

        // Pro Termin die ersten `free` Plaetze promote - ein DML-Zug.
        Map<Id, Integer> promotedPerDate = new Map<Id, Integer>();
        List<Booking__c> toPromote = new List<Booking__c>();
        for (Booking__c w : waiting) {
            Integer capacity = capacityByDate.containsKey(w.Course_Date__c)
                    ? capacityByDate.get(w.Course_Date__c) : 0;
            Integer booked = bookedByDate.containsKey(w.Course_Date__c)
                    ? bookedByDate.get(w.Course_Date__c) : 0;
            Integer used = promotedPerDate.containsKey(w.Course_Date__c)
                    ? promotedPerDate.get(w.Course_Date__c) : 0;
            Integer free = capacity - booked;
            if (used < free) {
                w.Status__c = 'Booked';
                toPromote.add(w);
                promotedPerDate.put(w.Course_Date__c, used + 1);
            }
        }
        if (toPromote.isEmpty()) {
            return;
        }
        isPromoting = true;
        try {
            update toPromote; // EIN DML-Zug (Haus-Bulkification)
        } finally {
            isPromoting = false;
        }
        // Benachrichtigung: wer hat gebucht (CreatedById), PO-Ruling 3.
        List<BookingPromotionNotifier.Promotion> promotions =
                new List<BookingPromotionNotifier.Promotion>();
        for (Booking__c b : toPromote) {
            promotions.add(new BookingPromotionNotifier.Promotion(
                    b.Id, b.CreatedById, b.Contact__c,
                    dateLabelByDate.get(b.Course_Date__c)));
        }
        BookingPromotionNotifier.notifyPromotions(promotions);
    }
}