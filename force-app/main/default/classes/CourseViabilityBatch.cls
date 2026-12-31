/**
 * [SCRUM-577] Nightly Viability-Check (AC1): Termine mit Date__c =
 * TODAY+14 (Prueffenster zwei Wochen vorher), Decision__c = Open,
 * Min_Participants__c gesetzt, Marker Viability_Notified__c = false.
 * EIN gruppierierte Aggregat-SOQL zaehlt die Booked-Zeilen je Termin;
 * unter der Mindestteilnehmerzahl -> ViabilityNotifier an die
 * aufgeloeste Owner-Person + Marker true (SYSTEM_MODE + Static-Flag,
 * Haus-576-Muster; Guard DateDecisionGuard laesst System-Schreibzuege
 * durch).
 *
 * Idempotenz: der Marker verhindert doppelte Benachrichtigung bei
 * mehrfachen Batch-Laeufen (AC1-Test testAC1_marker_idempotent).
 *
 * 582-Naht: nur Zukunft (Fenster ist TODAY+14 per Definition).
 *
 * Org-Step: dieser Batch laeuft nie von selbst - der Scheduler-Eintrag
 * wird NICHT per Deploy angelegt (Haus 550):
 *
 *   System.schedule('SCRUM-577 CourseViabilityWatch', '0 0 5 * * ?',
 *                   new CourseViabilityScheduler());
 *
 * Test-Org: Org-Step durch developer-agent. Prod-Org: bei Release
 * durch @devops-agent. OHNE diesen Schritt laeuft der Code deployed,
 * aber NIE.
 *
 * @author developer-agent
 * @date 2026-12-31
 */
global class CourseViabilityBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer DEFAULT_BATCH_SIZE = 200;

    /** Prueffenster in Tagen vor dem Kurstermin (Design: zwei Wochen). */
    @TestVisible public static Integer windowDays = 14;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // Dynamic SOQL mit Bare-Date-Literal (Haus-553-Messung:
        // Arithmetic auf TODAY in Dynamic SOQL refuseed, String.valueOf
        // als bare yyyy-MM-dd Literal funktioniert).
        Date windowDate = Date.today().addDays(windowDays);
        return Database.getQueryLocator(
            'SELECT Id, Date__c, Min_Participants__c, Course__c, ' +
            'Course__r.Program_Owner__c, Course__r.OwnerId ' +
            'FROM Course_Date__c ' +
            'WHERE Date__c = ' + String.valueOf(windowDate) + ' ' +
            'AND (Decision__c = null OR Decision__c = \'Open\') ' +
            'AND Min_Participants__c != null ' +
            'AND (Viability_Notified__c = false OR Viability_Notified__c = null)');
    }

    public void execute(Database.BatchableContext bc, List<Course_Date__c> scope) {
        if (scope.isEmpty()) {
            return;
        }
        Set<Id> scopeIds = new Set<Id>();
        Map<Id, Course_Date__c> byId = new Map<Id, Course_Date__c>();
        for (Course_Date__c cd : scope) {
            scopeIds.add(cd.Id);
            byId.put(cd.Id, cd);
        }
        // EIN Aggregat fuer alle Termine im Scope - nie SOQL in Schleifen.
        Map<Id, Integer> bookedByDate = new Map<Id, Integer>();
        for (AggregateResult r : [
                SELECT Course_Date__c, COUNT(Id) cnt
                FROM Booking__c
                WHERE Course_Date__c IN :scopeIds AND Status__c = 'Booked'
                WITH SYSTEM_MODE
                GROUP BY Course_Date__c]) {
            bookedByDate.put((Id) r.get('Course_Date__c'), ((Integer) r.get('cnt')));
        }
        List<Course_Date__c> toMark = new List<Course_Date__c>();
        for (Course_Date__c cd : scope) {
            Integer min = cd.Min_Participants__c == null ? 0 : cd.Min_Participants__c.intValue();
            Integer booked = bookedByDate.containsKey(cd.Id) ? bookedByDate.get(cd.Id) : 0;
            if (booked >= min) {
                continue; // genug Leute - kein Notifier, Marker bleibt false
            }
            // Unterbesetzt: Marker + Notifier an aufgeloeste Owner-Person.
            toMark.add(new Course_Date__c(Id = cd.Id, Viability_Notified__c = true));
            Id ownerId = cd.Course__r != null
                ? (cd.Course__r.Program_Owner__c != null
                    ? cd.Course__r.Program_Owner__c
                    : cd.Course__r.OwnerId)
                : null;
            ViabilityNotifier.notifyUnderstaffed(
                cd.Id, ownerId,
                cd.Date__c == null ? null : String.valueOf(cd.Date__c),
                booked, min);
        }
        if (toMark.isEmpty()) {
            return;
        }
        // Marker-DML in EINEM Schritt, SYSTEM_MODE + Static-Flag
        // (DateDecisionGuard.systemWrite laesst System-Schreibzuege durch).
        DateDecisionGuard.systemWrite = true;
        try {
            Database.update(toMark, false, AccessLevel.SYSTEM_MODE);
        } finally {
            DateDecisionGuard.systemWrite = false;
        }
    }

    public void finish(Database.BatchableContext bc) {
        // Benachrichtigungen gehen pro Chunk in execute() heraus; nichts
        // wird am Ende aggregiert (Batchable verlangt die Methode).
    }
}
