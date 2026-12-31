/**
 * [SCRUM-577] Guard-Logik fuer Course_Date__c.Decision__c (Design
 * docs/SCRUM-577-design.md). Duenne Trigger-Verdrahtung im
 * CourseDateTrigger (Hausregel: ein Trigger pro Objekt), Logik hier.
 *
 * (a) Decision__c-Wechsel nur durch die aufgeloesste ProgramOwnerPerson
 *     (Course__r.Program_Owner__c ?? Course__r.OwnerId), sonst addError.
 *     Defense in Depth ueber der PS-Grenze (SCRUM577_Viability_Control).
 * (b) Decision__c = Cancelled ist terminal: kein Feld eines cancelled
 *     Termins aenderbar (ausser System-Kontext).
 * (c) Viability_Notified__c system-verwaltet: User-Aenderung -> addError
 *     (Haus-576-SYSTEM_MANAGED-Muster). Der Batch schreibt den Marker
 *     per SYSTEM_MODE + staticWrite-Flag (Engine-Space-Pattern Haus 553
 *     DemoReservationGuard.batchContext).
 * (d) Held ist von Open aus erreichbar und zuruecknehmbar; von
 *     Cancelled fuehrt kein Weg zurueck (deckt (b) ab).
 *
 * Rebooking_Of__c ist ein Booking__c-Feld und liegt deshalb im
 * BookingHandler (ein Trigger pro Objekt) - nicht hier.
 *
 * Bulkification: EINE Query pro Trigger-Event (geaenderte Termine mit
 * Kurs-Join), keine SOQL in Schleifen. Queries mit SYSTEM_MODE (Haus
 * 521 ADR-3): der entscheidende Owner hat kein garantierter
 * Course__c-Read ueber die 574-Gruppe hinaus; Guard-Entscheidung ist
 * System-Verhalten.
 */
public without sharing class DateDecisionGuard {

    /** Engine-Space (Haus 553): System-Schreibzuege (Batch-Marker)
     *  duerfen die system-verwalteten Felder setzen. */
    @TestVisible public static Boolean systemWrite = false;

    public static void enforceGuards(List<Course_Date__c> newList,
                                     Map<Id, Course_Date__c> oldMap) {
        // Kandidaten: Update-Zeilen mit Decision-/Marker-Aenderung oder
        // altem Stand Cancelled (terminal prueft ALLE Feldaenderungen).
        List<Course_Date__c> toCheck = new List<Course_Date__c>();
        Set<Id> checkIds = new Set<Id>();
        for (Course_Date__c cd : newList) {
            Course_Date__c old = oldMap.get(cd.Id);
            if (old == null) {
                continue;
            }
            Boolean decisionChanged = old.Decision__c != cd.Decision__c;
            Boolean markerChanged = old.Viability_Notified__c != cd.Viability_Notified__c;
            Boolean wasCancelled = old.Decision__c == 'Cancelled';
            if (decisionChanged || markerChanged || wasCancelled) {
                toCheck.add(cd);
                checkIds.add(cd.Id);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }

        // EINE Query: Entscheidung + aufgeloester Owner je Termin.
        Map<Id, Course_Date__c> fresh = new Map<Id, Course_Date__c>();
        for (Course_Date__c cd : [
                SELECT Id, Decision__c, Viability_Notified__c, Course__c,
                       Course__r.Program_Owner__c, Course__r.OwnerId
                FROM Course_Date__c
                WHERE Id IN :checkIds
                WITH SYSTEM_MODE]) {
            fresh.put(cd.Id, cd);
        }

        for (Course_Date__c cd : newList) {
            Course_Date__c old = oldMap.get(cd.Id);
            if (old == null) {
                continue;
            }
            Course_Date__c row = fresh.get(cd.Id);
            if (row == null) {
                continue;
            }
            // (c) Marker system-verwaltet.
            if (old.Viability_Notified__c != cd.Viability_Notified__c && !systemWrite) {
                cd.addError('SCRUM-577: Viability_Notified__c is system-managed '
                    + 'and cannot be changed.');
                continue;
            }
            // (b) Cancelled ist terminal: keine Feldaenderung.
            if (old.Decision__c == 'Cancelled' && !systemWrite) {
                Boolean anyChange = false;
                for (String f : new List<String>{ 'Date__c', 'Capacity__c',
                        'Min_Participants__c', 'Trainer__c', 'Course__c',
                        'Location_Type__c', 'Decision__c' }) {
                    if (cd.get(f) != old.get(f)) {
                        anyChange = true;
                        break;
                    }
                }
                if (anyChange) {
                    cd.addError('SCRUM-577: a cancelled course date is terminal '
                        + 'and cannot be changed.');
                    continue;
                }
            }
            // (a)+(d) Decision-Wechsel: nur aufgeloeste Owner-Person,
            // erlaubte Transitionen Open<->Held, *->Cancelled (Owner),
            // Cancelled->* blockiert (terminal).
            if (old.Decision__c != cd.Decision__c) {
                if (old.Decision__c == 'Cancelled') {
                    cd.addError('SCRUM-577: the decision of a cancelled course '
                        + 'date is terminal.');
                    continue;
                }
                Id ownerId = row.Course__r != null
                    ? (row.Course__r.Program_Owner__c != null
                        ? row.Course__r.Program_Owner__c
                        : row.Course__r.OwnerId)
                    : null;
                if (ownerId == null || ownerId != UserInfo.getUserId()) {
                    cd.addError('SCRUM-577: only the program owner of the '
                        + 'course may change the date decision.');
                    continue;
                }
                String startValue = old.Decision__c == null ? 'Open' : old.Decision__c;
                String endValue = cd.Decision__c == null ? 'Open' : cd.Decision__c;
                Boolean allowed = (startValue.equals('Open') && endValue.equals('Held'))
                    || (startValue.equals('Held') && endValue.equals('Open'))
                    || endValue.equals('Cancelled');
                if (!allowed) {
                    cd.addError('SCRUM-577: invalid decision transition '
                        + startValue + ' -> ' + endValue + '.');
                }
            }
        }
    }
}