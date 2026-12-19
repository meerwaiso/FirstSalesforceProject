/**
 * SCRUM-542: „Anderen Kanal versuchen" nach 3 verpassten Anrufen in Folge.
 *
 * Dünner Dispatcher (Haus-Muster 413) reicht Trigger-Kontext; diese Klasse
 * rechnet pro Kontakt. Kein History-Scan (AC7 strukturell): Increment läuft
 * ausschliesslich im After-Insert-Zweig auf frisch geloggten Call-Tasks.
 *
 * Anruf-Identität (ADR-2, korrigiert 19.12.): Task.Type == 'Call' — Type ist
 * Picklist (Call/Meeting/Other/Email, gemessen 19.12. via deployter 62.0-Probe;
 * die frühere Annahme „Type entfernt" war ein FLS-Blindfleck des CLI-Benutzers),
 * Subject ist in Prod Freitext. Kontakt-Bezug über WhoId mit 003-Präfix
 * (Haus 413), ActivityDate gesetzt (Haus 504).
 * Outcome (ADR-3): Status != 'Completed' + ActivityDate <= heute beim INSERT
 * = verpasst; Status = 'Completed' = erreicht. Abgeschlossene E-Mail-Tasks und
 * beendete Termine (Event, Ende-Regel Haus 504) resetten ebenfalls.
 *
 * Governor: <= 3 SOQL + <= 3 DML pro Durchlauf (Task-Marker, Contact, Event-
 * Sideeffekt), kein SOQL in Loops.
 */
public without sharing class MissedCallStreakHandler {

    private static final Integer THRESHOLD = 3;

    /** Task after insert: verpasste Anrufe zählen, erreichte Kontakte resetten. */
    public static void handleTaskInsert(List<Task> newTasks) {
        List<Task> counted = new List<Task>();
        Map<Id, Integer> delta = new Map<Id, Integer>();
        Map<Id, Date> lastDate = new Map<Id, Date>();
        Set<Id> resetContacts = new Set<Id>();

        for (Task t : newTasks) {
            if (!isContactTask(t)) {
                continue;
            }
            if (isMissedCall(t)) {
                delta.put(t.WhoId, (delta.containsKey(t.WhoId) ? delta.get(t.WhoId) : 0) + 1);
                // Späterer Anruf desselben Tags überschreibt das Datum (max).
                if (!lastDate.containsKey(t.WhoId) || t.ActivityDate > lastDate.get(t.WhoId)) {
                    lastDate.put(t.WhoId, t.ActivityDate);
                }
                counted.add(t);
            } else if (isReached(t)) {
                // Ein erreichter Kontakt in diesem Batch dominiert das Increment
                // (sichere Richtung: zu wenig zählen statt Übertag-Markierung).
                resetContacts.add(t.WhoId);
            }
        }
        // Kontakte, die sowohl Increment als auch Reset abbekommen, resetten.
        for (Id cid : resetContacts) {
            delta.remove(cid);
        }
        if (delta.isEmpty() && resetContacts.isEmpty()) {
            return;
        }

        // 1 SOQL: aktueller Zustand der betroffenen Kontakte.
        Set<Id> contactIds = new Set<Id>(delta.keySet());
        contactIds.addAll(resetContacts);
        Map<Id, Contact> cur = new Map<Id, Contact>([
            SELECT Id, Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c
            FROM Contact
            WHERE Id IN :contactIds
        ]);

        List<Contact> toUpdate = new List<Contact>();
        for (Id cid : contactIds) {
            Contact c = cur.get(cid);
            if (c == null) {
                continue;
            }
            Integer newStreak;
            Date newDate;
            Boolean newMarker;
            if (resetContacts.contains(cid)) {
                newStreak = 0;
                newDate = null;
                newMarker = false;
            } else {
                newStreak = (c.Missed_Call_Streak__c == null ? 0 : c.Missed_Call_Streak__c.intValue())
                    + delta.get(cid);
                newDate = lastDate.get(cid);
                newMarker = newStreak >= THRESHOLD;
            }
            // mustWrite-Guard (Haus 413): nur echte Änderungen draften.
            Boolean changed = (c.Missed_Call_Streak__c == null ? 0 : c.Missed_Call_Streak__c.intValue()) != newStreak
                || c.Last_Missed_Call_Date__c != newDate
                || c.Try_Another_Channel__c != newMarker;
            if (changed) {
                toUpdate.add(new Contact(
                    Id = cid,
                    Missed_Call_Streak__c = newStreak,
                    Last_Missed_Call_Date__c = newDate,
                    Try_Another_Channel__c = newMarker
                ));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        // Task-Marker in einem gebundenen Update-DML (AC6-Rollback-Basis).
        // Trigger.new ist im After-Kontext READ-ONLY (gemessen: FinalException
        // "Record is read-only" bei Feld-Zuweisung, Zeile nach Contact-Update)
        // -> neue Instanzen per Id bauen.
        if (!counted.isEmpty()) {
            List<Task> markerUpdates = new List<Task>();
            for (Task t : counted) {
                markerUpdates.add(new Task(Id = t.Id, Missed_Call_Counted__c = true));
            }
            update markerUpdates;
        }
    }

    /**
     * Task after update: nur Reset-Übergänge (new qualifies reached, old nicht).
     * Kein Increment im Update-Zweig — strukturelle No-Retroactive-Garantie (AC7).
     * Marker-Änderungen des Handlers selbst fallen nicht unter ein Prädikat.
     * Alte UND neue WhoId behandeln (Haus-504-Superset).
     */
    public static void handleTaskUpdate(List<Task> newTasks, Map<Id, Task> oldMap) {
        Set<Id> resetContacts = new Set<Id>();
        for (Task n : newTasks) {
            Task o = oldMap.get(n.Id);
            Boolean nReached = isContactTask(n) && isReached(n);
            Boolean oReached = (o != null) && isContactTask(o) && isReached(o);
            if (nReached && !oReached) {
                if (n.WhoId != null) {
                    resetContacts.add(n.WhoId);
                }
                if (o != null && o.WhoId != null) {
                    resetContacts.add(o.WhoId);
                }
            }
        }
        if (resetContacts.isEmpty()) {
            return;
        }
        List<Contact> toUpdate = new List<Contact>();
        for (Contact c : [
            SELECT Id, Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c
            FROM Contact
            WHERE Id IN :resetContacts
        ]) {
            Boolean changed = (c.Missed_Call_Streak__c != null && c.Missed_Call_Streak__c.intValue() != 0)
                || c.Last_Missed_Call_Date__c != null
                || c.Try_Another_Channel__c;
            if (changed) {
                toUpdate.add(new Contact(
                    Id = c.Id,
                    Missed_Call_Streak__c = 0,
                    Last_Missed_Call_Date__c = null,
                    Try_Another_Channel__c = false
                ));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    /**
     * Task after delete: nur markierte (gezählte) Tasks rollieren zurück.
     * Streak = max(0, Streak-1); unter Schwelle → Marker false.
     */
    public static void handleTaskDelete(List<Task> oldTasks) {
        Set<Id> affected = new Set<Id>();
        for (Task t : oldTasks) {
            if (t.Missed_Call_Counted__c && isContactId(t.WhoId)) {
                affected.add(t.WhoId);
            }
        }
        if (affected.isEmpty()) {
            return;
        }
        List<Contact> toUpdate = new List<Contact>();
        for (Contact c : [
            SELECT Id, Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c
            FROM Contact
            WHERE Id IN :affected
        ]) {
            Integer curStreak = (c.Missed_Call_Streak__c == null ? 0 : c.Missed_Call_Streak__c.intValue());
            Integer newStreak = Math.max(0, curStreak - 1);
            Boolean newMarker = c.Try_Another_Channel__c && newStreak >= THRESHOLD;
            if (curStreak != newStreak || c.Try_Another_Channel__c != newMarker) {
                toUpdate.add(new Contact(
                    Id = c.Id,
                    Missed_Call_Streak__c = newStreak,
                    Try_Another_Channel__c = newMarker
                ));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    /** Event after insert/update: beendeter Termin (End-Regel Haus 504) → Reset. */
    public static void handleEventUpsert(List<Event> events) {
        Set<Id> resetContacts = new Set<Id>();
        DateTime now = DateTime.now();
        Date today = Date.today();
        for (Event e : events) {
            if (!isContactId(e.WhoId)) {
                continue;
            }
            // Ende-Regel Haus 504 (AccountLastContactHandler): beendet =
            // EndDateTime <= now; EndDateTime = null && ActivityDate <= heute
            // zaehlt als All-Day-Ende. KEIN e.AllDayEvent — das Feld existiert
            // in diesem Org-Wörterbuch nicht (gemessen: Compile-Fehler
            // "Variable does not exist: AllDayEvent").
            Boolean ended = (e.EndDateTime != null)
                ? (e.EndDateTime <= now)
                : (e.ActivityDate != null && e.ActivityDate <= today);
            if (ended) {
                resetContacts.add(e.WhoId);
            }
        }
        if (resetContacts.isEmpty()) {
            return;
        }
        List<Contact> toUpdate = new List<Contact>();
        for (Contact c : [
            SELECT Id, Missed_Call_Streak__c, Last_Missed_Call_Date__c, Try_Another_Channel__c
            FROM Contact
            WHERE Id IN :resetContacts
        ]) {
            Boolean changed = (c.Missed_Call_Streak__c != null && c.Missed_Call_Streak__c.intValue() != 0)
                || c.Last_Missed_Call_Date__c != null
                || c.Try_Another_Channel__c;
            if (changed) {
                toUpdate.add(new Contact(
                    Id = c.Id,
                    Missed_Call_Streak__c = 0,
                    Last_Missed_Call_Date__c = null,
                    Try_Another_Channel__c = false
                ));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    // ── Prädikate (Design SCRUM-542, exakt) ──────────────────────────────────

    private static Boolean isContactId(Id whoId) {
        return whoId != null && String.valueOf(whoId).startsWith('003');
    }

    private static Boolean isContactTask(Task t) {
        return isContactId(t.WhoId) && t.ActivityDate != null;
    }

    /** Verpasster Anruf: Type 'Call', nicht abgeschlossen, Versuchsdatum heute/früher. */
    public static Boolean isMissedCall(Task t) {
        return isContactTask(t) && t.Type == 'Call'
            && t.Status != 'Completed' && t.ActivityDate <= Date.today();
    }

    /** Erreichter Anruf: Type 'Call', abgeschlossen. */
    public static Boolean isReachedCall(Task t) {
        return isContactTask(t) && t.Type == 'Call' && t.Status == 'Completed';
    }

    /** Geloggter E-Mail-Kontakt: Type 'Email', abgeschlossen. */
    public static Boolean isEmailContact(Task t) {
        return isContactTask(t) && t.Type == 'Email' && t.Status == 'Completed';
    }

    /** Reset-signalgebende Aktivität (Call erreicht ODER E-Mail-Kontakt). */
    public static Boolean isReached(Task t) {
        return isReachedCall(t) || isEmailContact(t);
    }
}