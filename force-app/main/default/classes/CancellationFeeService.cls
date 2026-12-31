/**
 * [SCRUM-576] Stornogebuehren-Service (Design docs/SCRUM-576-design.md).
 *
 * Aufrufpfad: BookingHandler.handleAfterUpdate sammelt die Transitionen
 * nach Cancelled undruft createFees EINMAL pro Trigger-Event (Haus-Regel:
 * Logik im Service, ein Trigger pro Objekt).
 *
 * Werktagsregel (EXACT, Design-Abschnitt "Working-day rule"):
 *   N = Anzahl Werktage d mit stornoDatum < d < kurstermin (strikt
 *       zwischen; beide Randtage zaehlen NICHT).
 *   Werktag = Mo-Fr und Datum__c nicht in Feiertag__c (SCRUM-550).
 *   Stufen (Policy-Singleton): N >= Free_Threshold -> frei;
 *   N <= Half_Threshold -> voll; sonst -> haelfte.
 *   Grenzfall: Storno am/nach dem Termin -> N = 0 -> voll.
 *
 * Company/Substitution-Grunda: Fee_Amount = 0 (AC5/AC4, Ruling-1-Erbe).
 * Snapshot (AC2): Policy-Werte + Base_Price werden beim Anlegen kopiert;
 * spaetere Aenderungen alterieren den Fee-Datensatz nicht.
 *
 * System-Zugariffe (Haus 506/521 ADR-3 + 537): alle Queries mit
 * WITH SYSTEM_MODE (Buchungs-Staff hat kein Feiertag__/Policy-/
 * Course__c-Preis-Lesezeug), Fee-Insert via Database.insert(...,
 * AccessLevel.SYSTEM_MODE) (Staff hat kein Create auf dem Fee-Objekt).
 *
 * Governor: konstant 3 Queries pro Event (Buchung+Termin+Preis, Policy,
 * Feiertag ueber den gesamten Bereich), kein SOQL in Schleifen, EIN
 * DML-Zug. Der Werktag-Loop laeuft ueber Kalendertage (max. ~Range),
 * bulk-sicher gemessen-Design (Design-Abschnitt Implementation).
 *
 * 582-Naht: der Hook ist after-UPDATE (Transition). Migrierte Zeilen
 * mit explizitem Cancelled-Status (Insert-Pfad, 575-Naht) feuern keine
 * Transition -> keine Fee-Datensaetze fuer Historie (gewuenscht).
 */
public without sharing class CancellationFeeService {

    /** Einmaliger Einstieg pro Trigger-Event. */
    public static void createFees(List<Booking__c> cancelledBookings) {
        if (cancelledBookings == null || cancelledBookings.isEmpty()) {
            return;
        }
        Set<Id> bookingIds = new Set<Id>();
        for (Booking__c b : cancelledBookings) {
            bookingIds.add(b.Id);
        }

        // Q1: Buchungen + Termin + Kurstermin-Datum + Kurspreis in EINER
        // Query (Join-Pfade; Default-Relationship-Namen, Skill 555).
        // Syntax gemessen (575-Befund): WITH SYSTEM_MODE schliesst die
        // eckige Klammer NICHT - das Query-Ende steht VOR ');'.
        List<Booking__c> freshRows = [
                SELECT Id, Course_Date__c, Course_Date__r.Date__c,
                       Course_Date__r.Course__r.Price__c, Cancellation_Reason__c
                FROM Booking__c
                WHERE Id IN :bookingIds
                WITH SYSTEM_MODE];
        Map<Id, Booking__c> fresh = new Map<Id, Booking__c>();
        for (Booking__c b : freshRows) {
            fresh.put(b.Id, b);
        }

        // Q2: Policy-Singleton (ein Datensatz, Haus-509-Garantie).
        // Syntax gemessen: WITH SYSTEM_MODE steht VOR LIMIT (der Parser
        // erwartet nach LIMIT das Query-Ende).
        Training_Fee_Policy__c policy = null;
        List<Training_Fee_Policy__c> policies = [
                SELECT Free_Threshold_Working_Days__c, Half_Threshold_Working_Days__c,
                       Half_Percent__c, Full_Percent__c
                FROM Training_Fee_Policy__c
                WITH SYSTEM_MODE
                LIMIT 1];
        if (!policies.isEmpty()) {
            policy = policies[0];
        }
        if (policy == null) {
            // Policy fehlt (erst einmalig im App-UI geseded): keine
            // Stufenkalkulation moeglich. Cancellation bleibt wirksam,
            // Fee wird uebersprungen und geloggt - ein Booking-Cancel
            // darf am fehlenden Fee-Objekt nicht scheitern.
            System.debug('SCRUM-576 CancellationFeeService: no policy record - '
                + 'fees skipped for ' + bookingIds.size() + ' cancellations.');
            return;
        }

        // Q3: Feiertage ueber den GESAMTEN Bereich (min Storno - max
        // Kurstermin), eine Query fuer alle Buchungen.
        Date minDate = Date.today();
        Date maxDate = Date.today();
        for (Booking__c b : fresh.values()) {
            if (b.Course_Date__r != null && b.Course_Date__r.Date__c != null) {
                if (b.Course_Date__r.Date__c > maxDate) {
                    maxDate = b.Course_Date__r.Date__c;
                }
            }
        }
        Set<Date> holidays = new Set<Date>();
        for (Feiertag__c f : [
                SELECT Datum__c
                FROM Feiertag__c
                WHERE Datum__c >= :minDate AND Datum__c <= :maxDate
                WITH SYSTEM_MODE]) {
            if (f.Datum__c != null) {
                holidays.add(f.Datum__c);
            }
        }

        Integer freeThreshold = policy.Free_Threshold_Working_Days__c == null
                ? 10 : policy.Free_Threshold_Working_Days__c.intValue();
        Integer halfThreshold = policy.Half_Threshold_Working_Days__c == null
                ? 3 : policy.Half_Threshold_Working_Days__c.intValue();
        Decimal halfPercent = policy.Half_Percent__c == null
                ? 50 : policy.Half_Percent__c.doubleValue();
        Decimal fullPercent = policy.Full_Percent__c == null
                ? 100 : policy.Full_Percent__c.doubleValue();

        List<Cancellation_Fee__c> fees = new List<Cancellation_Fee__c>();
        for (Booking__c b : fresh.values()) {
            if (b.Course_Date__r == null || b.Course_Date__r.Date__c == null) {
                // Termin ohne Datum kann keine Stufen rechnen - Fee
                // ueberspringen (574-Guards lassen ein Datum zu, aber
                // die Fee braucht es; kein Booking-Cancel blockieren).
                System.debug('SCRUM-576 CancellationFeeService: booking '
                    + b.Id + ' without course date - fee skipped.');
                continue;
            }
            Date cancelDate = Date.today();
            Date courseDate = b.Course_Date__r.Date__c;
            Integer n = countWorkingDays(cancelDate, courseDate, holidays);
            Decimal basePrice = b.Course_Date__r.Course__r != null
                && b.Course_Date__r.Course__r.Price__c != null
                    ? b.Course_Date__r.Course__r.Price__c : 0;
            String reason = b.Cancellation_Reason__c;
            Decimal amount;
            if (reason == 'Company' || reason == 'Substitution') {
                // AC5/AC4: company-initiierte Stornos und Ersatze sind frei
                // (Ruling-1-Erbe aus 575, PO 25217/25224).
                amount = 0;
            } else if (n >= freeThreshold) {
                amount = 0;
            } else if (n <= halfThreshold) {
                amount = (basePrice * fullPercent / 100).setScale(2);
            } else {
                amount = (basePrice * halfPercent / 100).setScale(2);
            }
            fees.add(new Cancellation_Fee__c(
                Booking__c = b.Id,
                Course_Date__c = b.Course_Date__c,
                Remaining_Working_Days__c = n,
                Policy_Free_Threshold__c = freeThreshold,
                Policy_Half_Threshold__c = halfThreshold,
                Policy_Half_Percent__c = halfPercent,
                Policy_Full_Percent__c = fullPercent,
                Base_Price__c = basePrice,
                Cancellation_Reason__c = reason,
                Fee_Amount__c = amount,
                Calculated_At__c = Datetime.now()));
        }
        if (fees.isEmpty()) {
            return;
        }
        // EIN DML-Zug, SYSTEM_MODE (Haus 506): Staff hat kein Create auf
        // Cancellation_Fee__c, der Trigger-Pfad darf fuer sie nicht
        // scheitern.
        Database.insert(fees, false, AccessLevel.SYSTEM_MODE);
    }

    /**
     * N = Werktage STRIKT zwischen from und to (beide Randtage zaehlen
     * nicht). Werktag = Mo-Fr ohne Feiertag. from >= to -> N = 0
     * (Storno am/nach dem Termin -> voll, Design-Grenzfall).
     * Kein SOQL in der Schleife - Feiertage kommen als Set von oben.
     */
    @TestVisible
    private static Integer countWorkingDays(Date startDate, Date endDate, Set<Date> holidays) {
        // 'from'/'to' sind Apex-reserved (compile-gemessen: Unexpected
        // token 'from') - start_date/end_date verwendet.
        if (startDate == null || endDate == null || startDate >= endDate) {
            return 0;
        }
        Integer n = 0;
        for (Date d = startDate.addDays(1); d < endDate; d = d.addDays(1)) {
            if (isWeekend(d)) {
                continue;
            }
            if (holidays.contains(d)) {
                continue;
            }
            n++;
        }
        return n;
    }

    /** Wochenend-Erkennung ohne platform-dayOfWeek (Haus-509, Compiler-
     *  gemessen 2026-12-06: dayOfWeek()/Schema.DayOfWeek existieren in
     *  diesem Org nicht): Zeller-Kongruenz, h = 0 (Sa) / 1 (So) am
     *  Wochenende. 1:1 aus DiscountApprovalService.isWeekend uebernommen. */
    @TestVisible
    public static Boolean isWeekend(Date d) {
        Integer y = d.year();
        Integer m = d.month();
        Integer q = d.day();
        if (m < 3) { m += 12; y -= 1; }
        Integer K = Math.mod(y, 100);
        Integer J = y / 100;
        Integer h = Math.mod(q + (13 * (m + 1)) / 5 + K + K / 4 + J / 4 + 5 * J, 7);
        return h == 0 || h == 1;
    }
}