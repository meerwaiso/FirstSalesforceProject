/**
 * [SCRUM-581] Controller fuer das LWC monthlyTrainingReport
 * (ADR im Design-Doc: Controller plus LWC-Dashboard nach dem 580-
 * Muster, LIVE-Aggregation, keine separate Speicherung, kein
 * Scheduler).
 *
 * Zugangsgate (AC5 plus PO 25214): Permission-Set-Mitgliedschaft
 * SCRUM581_Management_Report (PSA-Query auf die eigene Zuweisung,
 * eine SOQL) - sonst NO_ACCESS. Management-only ist personalbasiert,
 * kein FLS-Gate. Die Daten-Queries laufen SYSTEM_MODE (das Gate
 * sitzt IM Controller, 580-Muster).
 *
 * Aggregations-Semantik (Design-Defaults, PO-Flags non-blocking):
 * - Fill Rate (AC1): pro Termin = Booked / Capacity__c; pro Kurs =
 *   Summe(gebucht) / Summe(Kapazitaet) der Termine des Kurses im
 *   Monat. Zuordnung: Kursdatum-Monat (Date__c).
 * - No-Show (AC2): Zeilen mit Attended__c=false (die Result-GVS hat
 *   nur Passed/Failed - kein NoShow-Wert; No-Show ist das
 *   Teilnahmeflag, PO 25279). Zuordnung: Kursdatum-Monat.
 * - Trainings-Umsatz (AC3): Summe(Price__c x gebuchte Plaetze) pro
 *   Termin ("Kurspreis pro Participant" - platzbasiert).
 * - Stornogebuehren-Umsatz (AC3): Summe(Fee_Amount__c) wo
 *   Waived__c=false - SEPARAT ausgewiesen; erlassene Gebuehren sind
 *   kein kassierter Umsatz.
 * - Gap-Liste (AC4): account-level (Account plus Modell - keine
 *   individuelle PII per 25214), organisationsweit, as of
 *   Monatsende; Denominator = Modelle MIT Historie (Ruling
 *   25265(b)); Gap = hasHistory AND 0 aktive Zeilen.
 *
 * 582-Naht: Aggregationen SCHLIESSEN Is_Migrated__c-Zeilen EIN
 * (reale Historie - der Report ist rueckwaertsblickende Wahrheit;
 * die 580-Naht schloss Migriertes nur von REMINDERN aus).
 */
public with sharing class TrainingReportController {

    public class DateFillRow {
        @AuraEnabled public String dateLabel;
        @AuraEnabled public String courseTitle;
        @AuraEnabled public Decimal capacity;
        @AuraEnabled public Integer booked;
        @AuraEnabled public Decimal fillRate;
        public DateFillRow(String dateLabel, String courseTitle,
                           Decimal capacity, Integer booked,
                           Decimal fillRate) {
            this.dateLabel = dateLabel;
            this.courseTitle = courseTitle;
            this.capacity = capacity;
            this.booked = booked;
            this.fillRate = fillRate;
        }
    }

    public class CourseFillRow {
        @AuraEnabled public String courseTitle;
        @AuraEnabled public Decimal capacityTotal;
        @AuraEnabled public Integer bookedTotal;
        @AuraEnabled public Decimal fillRate;
        public CourseFillRow(String courseTitle, Decimal capacityTotal,
                             Integer bookedTotal, Decimal fillRate) {
            this.courseTitle = courseTitle;
            this.capacityTotal = capacityTotal;
            this.bookedTotal = bookedTotal;
            this.fillRate = fillRate;
        }
    }

    public class GapRow {
        @AuraEnabled public String accountName;
        @AuraEnabled public String modelName;
        public GapRow(String accountName, String modelName) {
            this.accountName = accountName;
            this.modelName = modelName;
        }
    }

    public class ReportData {
        @AuraEnabled public String status;   // OK | NO_ACCESS | ERROR
        @AuraEnabled public String message;
        @AuraEnabled public String yearMonth;
        @AuraEnabled public List<DateFillRow> fillByDate;
        @AuraEnabled public List<CourseFillRow> fillByCourse;
        @AuraEnabled public Integer noShowCount;
        @AuraEnabled public Decimal trainingRevenue;
        @AuraEnabled public Decimal feeRevenue;
        @AuraEnabled public List<GapRow> gapList;
        public ReportData() {
            this.fillByDate = new List<DateFillRow>();
            this.fillByCourse = new List<CourseFillRow>();
            this.gapList = new List<GapRow>();
            this.noShowCount = 0;
            this.trainingRevenue = Decimal.valueOf(0);
            this.feeRevenue = Decimal.valueOf(0);
        }
    }

    @AuraEnabled(cacheable=true)
    public static ReportData getReport(String yearMonth) {
        ReportData result = new ReportData();
        try {
            result.yearMonth = yearMonth;
            // --- Gate (AC5): PS-Mitgliedschaft des anfragenden Users.
            // (Gemessen: PermissionSet.DeveloperName ist in dieser Org
            // nicht SOQL-abfragbar - PermissionSet.Name geht.)
            Id currentUserId = UserInfo.getUserId();
            Integer memberships = [
                SELECT COUNT() FROM PermissionSetAssignment
                WHERE AssigneeId = :currentUserId
                AND PermissionSet.Name
                    = 'SCRUM581_Management_Report'];
            if (memberships == 0) {
                result.status = 'NO_ACCESS';
                result.message = 'Der Monatsreport ist nur fuer die '
                    + 'Geschaeftsleitung zuge schaerft (SCRUM-581).';
                return result;
            }
            // --- Monatsfenster aus "YYYY-MM".
            if (yearMonth == null || yearMonth.length() != 7) {
                result.status = 'ERROR';
                result.message = 'Ungueltiges Format, erwartet YYYY-MM.';
                return result;
            }
            String[] parts = yearMonth.split('-');
            Integer monthNum;
            try {
                monthNum = Integer.valueOf(parts[1]);
            } catch (Exception ignored) {
                monthNum = 0;
            }
            Date monthStart = Date.newInstance(
                Integer.valueOf(parts[0]), monthNum, 1);
            Date monthEnd = monthStart.addMonths(1).addDays(-1);
            // --- Query 1: Termine des Monats.
            List<Course_Date__c> dates = [
                SELECT Id, Date__c, Course__c, Course__r.Title__c,
                       Course__r.Price__c, Capacity__c
                FROM Course_Date__c
                WHERE Date__c >= :monthStart
                AND Date__c <= :monthEnd
                WITH SYSTEM_MODE];
            Map<Id, Integer> bookedByDate = new Map<Id, Integer>();
            // --- Query 2: Buchungs-Aggregat pro Termin (Booked).
            // GEMESSE Org-Fakten (SCRUM-581): statische SOQL mit
            // GROUP BY + WITH SYSTEM_MODE parst dieser Compiler
            // NICHT; dynamische SOQL akzeptiert kein WITH SYSTEM_MODE.
            // Booking__c-OWD ist ReadWrite (gemessen) - User-Mode
            // liefert fuer jeden User mit Objekt-Zugriff (das Gate
            // sichert ihn) dieselben Zeilen wie System-Mode.
            String bookedDyn = 'SELECT Course_Date__c, COUNT(Id) '
                + 'FROM Booking__c '
                + 'WHERE Status__c = \'Booked\' '
                + 'AND Course_Date__r.Date__c >= '
                + String.valueOf(monthStart) + ' '
                + 'AND Course_Date__r.Date__c <= '
                + String.valueOf(monthEnd) + ' '
                + 'GROUP BY Course_Date__c';
            for (AggregateResult ar : Database.query(bookedDyn)) {
                bookedByDate.put(
                    (Id) ar.get('Course_Date__c'),
                    (Integer) ar.get('expr0'));
            }
            // --- Query 3: No-Show-Zaehler (Attended=false).
            // (Gemessen: COUNT() mit SYSTEM_MODE ist hier skalar
            // typisiert - Direktzuweisung an Integer.)
            result.noShowCount = [
                SELECT COUNT()
                FROM Course_Attendance__c
                WHERE Attended__c = false
                AND Course_Date__r.Date__c >= :monthStart
                AND Course_Date__r.Date__c <= :monthEnd
                WITH SYSTEM_MODE];
            // --- Query 4: Gebuehren-Umsatz (Waived=false).
            // (Gemessen: SUM-Query wird vom Compiler als
            // List<AggregateResult> typisiert - Extraktion ueber
            // expr0, nicht Direkt-Zuweisung an Decimal.)
            AggregateResult[] feeAr = [
                SELECT SUM(Fee_Amount__c)
                FROM Cancellation_Fee__c
                WHERE Waived__c = false
                AND Course_Date__r.Date__c >= :monthStart
                AND Course_Date__r.Date__c <= :monthEnd
                WITH SYSTEM_MODE];
            result.feeRevenue = feeAr.isEmpty()
                    || feeAr[0].get('expr0') == null
                ? Decimal.valueOf(0)
                : (Decimal) feeAr[0].get('expr0');
            // --- Fill Rate pro Termin + Kurs-Rollup + Umsatz.
            Map<String, Decimal> capByCourse = new Map<String, Decimal>();
            Map<String, Integer> bookedByCourse = new Map<String, Integer>();
            Map<String, String> titleByCourse = new Map<String, String>();
            Decimal trainingRevenue = 0;
            for (Course_Date__c d : dates) {
                String title = d.Course__r != null
                    ? d.Course__r.Title__c : null;
                Decimal cap = d.Capacity__c == null
                    ? Decimal.valueOf(0) : d.Capacity__c;
                Integer booked = bookedByDate.containsKey(d.Id)
                    ? (Integer) bookedByDate.get(d.Id) : 0;
                result.fillByDate.add(new DateFillRow(
                    String.valueOf(d.Date__c), title, cap, booked,
                    rate(booked, cap)));
                if (d.Course__c != null) {
                    if (!titleByCourse.containsKey(d.Course__c)) {
                        titleByCourse.put(d.Course__c, title);
                        capByCourse.put(d.Course__c,
                            Decimal.valueOf(0));
                        bookedByCourse.put(d.Course__c, 0);
                    }
                    capByCourse.put(d.Course__c,
                        capByCourse.get(d.Course__c) + cap);
                    bookedByCourse.put(d.Course__c,
                        bookedByCourse.get(d.Course__c) + booked);
                }
                Decimal price = d.Course__r != null
                        && d.Course__r.Price__c != null
                    ? d.Course__r.Price__c : 0;
                trainingRevenue += price * booked;
            }
            result.trainingRevenue = trainingRevenue.setScale(2);
            for (String courseId : capByCourse.keySet()) {
                result.fillByCourse.add(new CourseFillRow(
                    titleByCourse.get(courseId),
                    capByCourse.get(courseId),
                    bookedByCourse.get(courseId),
                    rate(bookedByCourse.get(courseId),
                         capByCourse.get(courseId))));
            }
            // --- Query 5: Gap-Liste as of Monatsende (alle Zeilen).
            List<Qualification__c> quals = [
                SELECT Contact__r.AccountId, Contact__r.Account.Name,
                       Device_Model__c, Device_Model__r.Name,
                       Valid_From__c, Valid_Until__c
                FROM Qualification__c
                WITH SYSTEM_MODE];
            Map<String, Boolean> hasHistoryByKey =
                new Map<String, Boolean>();
            Map<String, Integer> activeByKey = new Map<String, Integer>();
            Map<String, String> accountByKey = new Map<String, String>();
            Map<String, String> modelNameByKey = new Map<String, String>();
            for (Qualification__c q : quals) {
                if (q.Contact__r == null || q.Contact__r.AccountId == null
                        || q.Device_Model__c == null) {
                    continue;
                }
                String key = q.Contact__r.AccountId + '|'
                    + q.Device_Model__c;
                if (q.Device_Model__r != null
                        && q.Device_Model__r.Name != null
                        && !modelNameByKey.containsKey(key)) {
                    modelNameByKey.put(key, q.Device_Model__r.Name);
                }
                Boolean hasHistory = q.Valid_From__c != null
                        && q.Valid_From__c <= monthEnd;
                if (hasHistory) {
                    hasHistoryByKey.put(key, true);
                }
                Boolean active = q.Valid_From__c != null
                        && q.Valid_From__c <= monthEnd
                        && (q.Valid_Until__c == null
                            || q.Valid_Until__c >= monthEnd);
                if (active) {
                    activeByKey.put(key,
                        activeByKey.containsKey(key)
                        ? activeByKey.get(key) + 1 : 1);
                }
                if (q.Contact__r.Account != null
                        && q.Contact__r.Account.Name != null
                        && !accountByKey.containsKey(key)) {
                    accountByKey.put(key, q.Contact__r.Account.Name);
                }
            }
            List<String> gapKeys = new List<String>();
            for (String key : hasHistoryByKey.keySet()) {
                Integer act = activeByKey.containsKey(key)
                    ? activeByKey.get(key) : 0;
                if (act == 0) {
                    gapKeys.add(key);
                }
            }
            gapKeys.sort();
            for (String key : gapKeys) {
                result.gapList.add(new GapRow(
                    accountByKey.get(key), modelNameByKey.get(key)));
            }
            result.status = 'OK';
            return result;
        } catch (Exception e) {
            result.status = 'ERROR';
            result.message = 'Report nicht verfuegbar: '
                + e.getMessage();
            return result;
        }
    }

    /** Fill Rate in Prozent (Scale 1); Kapazitaet 0 -> 0.
     *  (Gemessen: Capacity__c ist double/precision-3-Scale-0 - kein
     *  Integer.) */
    private static Decimal rate(Integer booked, Decimal capacity) {
        if (capacity == null || capacity == 0) {
            return Decimal.valueOf(0);
        }
        return ((Decimal.valueOf(booked) / capacity) * 100)
            .setScale(1);
    }
}