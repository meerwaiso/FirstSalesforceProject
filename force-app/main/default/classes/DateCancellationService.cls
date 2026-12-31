/**
 * [SCRUM-577] Absage-Kaskade + Rebook-Engine (Design
 * docs/SCRUM-577-design.md). Aufrufpfad: CourseDateTrigger after update,
 * Transition Decision__c -> Cancelled (nur durch die aufgeloeste Owner-
 * Person moeglich - Guard DateDecisionGuard (a)).
 *
 * Kaskade fuer EINEN Termin:
 *  1. Alle Booked+Waiting-Zeilen des Termins laden (Requested_At, Id
 *     sortiert = urspruengliche Reihenfolge).
 *  2. Status -> Cancelled + Cancellation_Reason__c = Company; der
 *     576-Hook (BookingHandler.handleAfterUpdate ->
 *     CancellationFeeService.createFees) erzeugt Fee-Zeilen mit Grund
 *     Company = 0 EUR (niemand zahlt, PO-Carry-over 25235/Ruling 1).
 *     isCancelling-Flag: die 575-Promotion RUHT fuer diesen Kaskaden-
 *     Kontext (sonst promotionte die Storno-Welle parallel zur Rebook-
 *     Engine auf ANDERE Termine - Design Rekursions-Grenze).
 *  3. Rebook-Engine: Zieltermine = gleicher Kurs, Date__c >= TODAY
 *     (575/582-Naht), Decision__c != Cancelled. Zieltermine VOR der
 *     Schleife geladen, Lock-Reihenfolge Id-sortiert (Haus 566/575:
 *     Id-Aufzaehlung ist unstabil), FOR UPDATE, Booked-Zaehl gegen
 *     Capacity__c. Umzubuchende: alte Booked (Requested_At, Id)
 *     ZUERST, dann alte Waiting. Neue Buchungen: Status Booked
 *     (explicit, 582-Naht im Insert-Handler respektiert) +
 *     Rebooking_Of__c = alte Buchung (Audit), Contact/Requested_At
 *     1:1 uebernommen. Fuellt den naechsten Termin bis Capacity,
 *     Ueberlauf in den naechsten; keine Zieltermine/keine Plaetze ->
 *     Outcome "kein Termin angeboten", nur Notifier-Log.
 *  4. RebookingNotifier an jeden urspruenglichen Bucher (Ruling-3-
 *     Kette: CreatedById -> aktiver Konteigentuemer -> Log-only).
 *
 * Governor: pro Aufruf konstant bounded - 1 Lock-SOQL (Buchungen),
 * 1 Zieltermin-Abfrage + 1 Lock-Abfrage VOR der Schleife, 1 Zaehl-
 * Aggregat, Storno-DML EIN Schritt, Rebook-Insert EIN Schritt,
 * Notifier-Ziele in Sammel-SOQLs. Keine SOQL in Schleifen.
 *
 * 582-Migrationsnaht: migrierte Historie feuert keine Decision-
 * Transition -> keine Kaskade.
 */
public without sharing class DateCancellationService {

    /** Kaskaden-Kontext: 575-Promotion fuer diese Storno-Welle ruhen. */
    @TestVisible public static Boolean isCancelling = false;

    public static void cascade(Id courseId, Id cancelledDateId) {
        if (cancelledDateId == null) {
            return;
        }
        // Q1: Alle aktiven Buchungen des Termins, urspruengliche
        // Reihenfolge (Requested_At, Id). SYSTEM_MODE (Haus 521 ADR-3):
        // der Ausloeser (Owner) hat kein Booking__c-Read-Garantie.
        List<Booking__c> rows = [
                SELECT Id, Status__c, Contact__c, CreatedById,
                       Requested_At__c, Course_Date__c
                FROM Booking__c
                WHERE Course_Date__c = :cancelledDateId
                  AND Status__c IN ('Booked', 'Waiting')
                WITH SYSTEM_MODE
                ORDER BY Requested_At__c ASC, Id ASC];

        List<RebookingNotifier.Outcome> outcomes =
                new List<RebookingNotifier.Outcome>();
        if (rows.isEmpty()) {
            // Termin ohne aktive Buchungen: keine Kaskade noetig.
            return;
        }

        // 2. Storno: EIN DML-Schritt, SYSTEM_MODE + isCancelling-Flag.
        List<Booking__c> toCancel = new List<Booking__c>();
        for (Booking__c b : rows) {
            b.Status__c = 'Cancelled';
            b.Cancellation_Reason__c = 'Company';
            toCancel.add(b);
        }
        isCancelling = true;
        try {
            Database.update(toCancel, false, AccessLevel.SYSTEM_MODE);
        } finally {
            isCancelling = false;
        }

        // 3. Rebook-Engine -> Outcome je alter Buchung sammeln.
        rebook(courseId, cancelledDateId, rows, outcomes);

        // 4. Notifier: je urspruenglicher Buchung eine Meldung.
        RebookingNotifier.notifyRebookings(outcomes);
    }

    /**
     * Rebook-Engine: fuellt die naechsten freien Termine desselben
     * Kurses (aufsteigend nach Date__c, >= TODAY, nicht cancelled).
     */
    private static void rebook(Id courseId, Id cancelledDateId,
                               List<Booking__c> oldRows,
                               List<RebookingNotifier.Outcome> outcomes) {
        // Q2: Zieltermine - VOR der Schleife, eine Query.
        List<Course_Date__c> targets = [
                SELECT Id, Date__c, Capacity__c
                FROM Course_Date__c
                WHERE Course__c = :courseId
                  AND Id != :cancelledDateId
                  AND Date__c >= :Date.today()
                  AND (Decision__c = null OR Decision__c != 'Cancelled')
                WITH SYSTEM_MODE
                ORDER BY Date__c ASC, Id ASC];
        if (targets.isEmpty()) {
            for (Booking__c b : oldRows) {
                outcomes.add(new RebookingNotifier.Outcome(
                        b.Id, b.CreatedById, b.Contact__c, false, null));
            }
            return;
        }

        // Lock-Reihenfolge deterministisch (Haus 566/575: Id-sortiert),
        // FOR UPDATE; die Date-Reihenfolge wird NACH dem Lock in
        // Memory wiederhergestellt.
        List<Id> sortedIds = new List<Id>();
        for (Course_Date__c t : targets) {
            sortedIds.add(t.Id);
        }
        sortedIds.sort();
        List<Course_Date__c> locked = [
                SELECT Id, Date__c, Capacity__c
                FROM Course_Date__c
                WHERE Id IN :sortedIds
                WITH SYSTEM_MODE
                FOR UPDATE];
        locked.sort();
        locked.sort(new TargetDateComparator());

        // Q3: Booked-Zaehl je Zieltermin (EIN Aggregat).
        Map<Id, Integer> bookedByDate = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Course_Date__c, COUNT(Id) cnt
                FROM Booking__c
                WHERE Course_Date__c IN :sortedIds AND Status__c = 'Booked'
                WITH SYSTEM_MODE
                GROUP BY Course_Date__c]) {
            bookedByDate.put((Id) r.get('Course_Date__c'), ((Integer) r.get('cnt')));
        }

        // Umbruch-Reihenfolge: alte Booked ZUERST (Requested_At, Id),
        // dann alte Waiting (Requested_At, Id).
        List<Booking__c> ordered = new List<Booking__c>();
        for (Booking__c b : oldRows) {
            if (b.Status__c == 'Booked') {
                ordered.add(b);
            }
        }
        for (Booking__c b : oldRows) {
            if (b.Status__c != 'Booked') {
                ordered.add(b);
            }
        }

        // Zuordnung: pro Zieltermin freier Platz; Ueberlauf in den
        // naechsten Termin.
        Integer tIdx = 0;
        List<Booking__c> toInsert = new List<Booking__c>();
        Map<Id, Booking__c> newByOld = new Map<Id, Booking__c>();
        Map<Id, Integer> usedByDate = new Map<Id, Integer>();
        for (Booking__c b : ordered) {
            while (tIdx < locked.size()) {
                Course_Date__c t = locked.get(tIdx);
                Integer capacity = t.Capacity__c == null ? 0 : t.Capacity__c.intValue();
                Integer booked = bookedByDate.containsKey(t.Id) ? bookedByDate.get(t.Id) : 0;
                Integer used = usedByDate.containsKey(t.Id) ? usedByDate.get(t.Id) : 0;
                if (booked + used < capacity) {
                    break;
                }
                tIdx++;
            }
            if (tIdx >= locked.size()) {
                continue; // Outcome wird in der Sammel-Schleife gesetzt
            }
            Course_Date__c target = locked.get(tIdx);
            Booking__c nb = new Booking__c(
                    Contact__c = b.Contact__c,
                    Course_Date__c = target.Id,
                    Status__c = 'Booked',
                    Rebooking_Of__c = b.Id,
                    Requested_At__c = b.Requested_At__c);
            toInsert.add(nb);
            newByOld.put(b.Id, nb);
            usedByDate.put(target.Id,
                    usedByDate.containsKey(target.Id) ? usedByDate.get(target.Id) + 1 : 1);
        }

        if (!toInsert.isEmpty()) {
            // EIN DML-Schritt, SYSTEM_MODE; isPromoting-Flag passiert
            // den 575-Guard "Waiting -> Booked nur System" (wie bei der
            // Promotion; der Insert-Pfad respektiert ohnehin den
            // expliziten Status - 582-Naht).
            BookingPromotionService.isPromoting = true;
            try {
                Database.insert(toInsert, false, AccessLevel.SYSTEM_MODE);
            } finally {
                BookingPromotionService.isPromoting = false;
            }
        }

        // Outcomes: rebookte Buchungen mit Zieltermin-Label, der Rest
        // als "kein Termin angeboten".
        Map<Id, String> labelByTarget = new Map<Id, String>();
        for (Course_Date__c t : locked) {
            labelByTarget.put(t.Id, t.Date__c == null ? null : String.valueOf(t.Date__c));
        }
        for (Booking__c b : oldRows) {
            Booking__c nb = newByOld.get(b.Id);
            outcomes.add(new RebookingNotifier.Outcome(
                    b.Id, b.CreatedById, b.Contact__c, nb != null,
                    nb != null ? labelByTarget.get(nb.Course_Date__c) : null));
        }
    }

    /** Sortiert Zieltermine aufsteigend nach Date__c (null zuerst). */
    private class TargetDateComparator implements Comparator<Course_Date__c> {
        public Integer compare(Course_Date__c a, Course_Date__c b) {
            if (a.Date__c == null && b.Date__c == null) {
                return 0;
            }
            if (a.Date__c == null) {
                return -1;
            }
            if (b.Date__c == null) {
                return 1;
            }
            if (a.Date__c < b.Date__c) {
                return -1;
            }
            if (a.Date__c > b.Date__c) {
                return 1;
            }
            return 0;
        }
    }
}
