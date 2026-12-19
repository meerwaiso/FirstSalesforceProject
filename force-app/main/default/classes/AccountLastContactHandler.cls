/**
 * SCRUM-504: Rollup „Letzter echter Kontakt" auf dem Account (Datum, Kanal, „von").
 *
 * Handelt die Recomputierung für alle übergebenen Account-Ids: ermittelt pro Account
 * die NEUESTE zählende Aktivität (abgeschlossener Call-/E-Mail-Task oder beendeter
 * Termin) und aktualisiert genau die Accounts, deren Werte sich geändert haben
 * (bzw. auf NULL zurücksetzt, wenn die letzte zählende Aktivität weggefallen ist).
 *
 * Abweichung vom Design-Doc (hier dokumentiert): designte Phase A
 * (SELECT MAX(ActivityDate) … GROUP BY WhatId) wird von der Org abgelehnt —
 * „field ActivityDate does not support aggregate operator MAX" (Probe 2026-12-04,
 * wörtliche Fehlermeldung; dieselbe Schranke steht in 413-ADR-1). Ersatz: das
 * bewährte 413-Muster — ORDER BY ActivityDate DESC, Id DESC + erster Eintrag pro
 * Account in Apex. Der Bound bleibt eingehalten: 4 SOQL (Task + Event + Account +
 * User) + 1 DML je Aufruf ≤ designte 6 SOQL + 1 DML (AC9).
 *
 * Zählregeln (Design): Task = Subject IN ('Call','Email') + Status='Completed' +
 * WhatId/ActivityDate != null. Event = WhatId/ActivityDate != null und
 * (EndDateTime <= now || EndDateTime = null && ActivityDate <= TODAY).
 * Winner = maximales (ActivityDate, Id-String); bei Gleichstand gewinnt der höhere
 * Id-String (Event '00U…' > Task '00T…' — ADR-5). Kanal: Task → Subject, Event →
 * 'Meeting'. „Von" = Name-Snapshot des Winner-Owners (ADR-2, kein Lookup(User)).
 * mustWrite: nur echte Änderungen werden gedraftet → 2. Lauf = 0 Writes
 * (Nachtlauf idempotent, 413/442-Muster).
 */
public without sharing class AccountLastContactHandler {

    /**
     * Rechnet für alle übergebenen Accounts die drei Rollup-Felder neu und
     * aktualisiert genau die Accounts, deren Werte sich geändert haben.
     * Gibt die Anzahl der Writes zurück.
     */
    public static Integer recompute(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return 0;
        }

        // Filter to Account IDs only (prefix '001'), ignore Contact/Lead/other WhatIds.
        Set<Id> ids = new Set<Id>();
        for (Id wid : accountIds) {
            if (String.valueOf(wid).startsWith('001')) {
                ids.add(wid);
            }
        }
        if (ids.isEmpty()) {
            return 0;
        }

        DateTime now = DateTime.now();
        Date today = Date.today();

        // 1. SOQL: zählende Tasks. MAX() wird von der Org für ActivityDate nicht
        // unterstützt → ORDER BY DESC; der erste Eintrag pro Account ist der
        // Task-Winner (maximales ActivityDate, bei Gleichstand maximaler Id-String).
        Map<Id, Task> taskWinners = new Map<Id, Task>();
        for (Task t : [
            SELECT Id, WhatId, ActivityDate, Subject, OwnerId
            FROM Task
            WHERE Subject IN ('Call', 'Email') AND Status = 'Completed'
              AND WhatId IN :ids
            ORDER BY ActivityDate DESC, Id DESC
        ]) {
            if (t.ActivityDate != null && !taskWinners.containsKey(t.WhatId)) {
                taskWinners.put(t.WhatId, t);
            }
        }

        // 2. SOQL: zählende Events — beendet (EndDateTime <= now) oder All-Day
        // (EndDateTime = null und ActivityDate <= heute). Gleiche Winner-Logik.
        Map<Id, Event> eventWinners = new Map<Id, Event>();
        for (Event e : [
            SELECT Id, WhatId, ActivityDate, EndDateTime, OwnerId
            FROM Event
            WHERE WhatId IN :ids
              AND (EndDateTime <= :now OR EndDateTime = null)
            ORDER BY ActivityDate DESC, Id DESC
        ]) {
            if (e.ActivityDate == null || eventWinners.containsKey(e.WhatId)) {
                continue;
            }
            Boolean counted = (e.EndDateTime == null)
                ? countsAllDay(e.ActivityDate, today)
                : (e.EndDateTime <= now);
            if (counted) {
                eventWinners.put(e.WhatId, e);
            }
        }

        // 3. Winner-Kür über beide Quellen: maximales (ActivityDate, Id-String).
        Map<Id, Date> winDate = new Map<Id, Date>();
        Map<Id, String> winChannel = new Map<Id, String>();
        Map<Id, Id> winOwner = new Map<Id, Id>();
        for (Id accountId : ids) {
            Task tw = taskWinners.get(accountId);
            Event ew = eventWinners.get(accountId);
            if (tw == null && ew == null) {
                continue; // keine zählende Aktivität → Felder werden auf NULL zurückgesetzt
            }
            Boolean eventWins;
            if (tw == null) {
                eventWins = true;
            } else if (ew == null) {
                eventWins = false;
            } else {
                eventWins = (ew.ActivityDate > tw.ActivityDate)
                    || (ew.ActivityDate == tw.ActivityDate
                        && String.valueOf(ew.Id) > String.valueOf(tw.Id));
            }
            if (eventWins) {
                winDate.put(accountId, ew.ActivityDate);
                winChannel.put(accountId, 'Meeting');
                winOwner.put(accountId, ew.OwnerId);
            } else {
                winDate.put(accountId, tw.ActivityDate);
                winChannel.put(accountId, tw.Subject);
                winOwner.put(accountId, tw.OwnerId);
            }
        }

        // 4. SOQL: aktueller Zustand der betroffenen Accounts (mustWrite-Vergleich).
        Map<Id, Account> cur = new Map<Id, Account>([
            SELECT Id, Last_Contact_Date__c, Last_Contact_Channel__c, Last_Contact_By__c
            FROM Account
            WHERE Id IN :ids
        ]);

        // 5. SOQL: Namen der Winner-Owner (ein Query für alle Accounts des Laufs).
        Set<Id> ownerIds = new Set<Id>();
        for (Id ownerId : winOwner.values()) {
            if (ownerId != null) {
                ownerIds.add(ownerId);
            }
        }
        Map<Id, User> users = ownerIds.isEmpty()
            ? new Map<Id, User>()
            : new Map<Id, User>([SELECT Id, Name FROM User WHERE Id IN :ownerIds]);

        List<Account> toUpdate = new List<Account>();
        for (Id accountId : ids) {
            Account a = cur.get(accountId);
            if (a == null) {
                continue;
            }
            Date newDate = winDate.get(accountId);
            String newChannel = winChannel.get(accountId);
            String newBy = null;
            if (winOwner.containsKey(accountId)) {
                User winner = users.get(winOwner.get(accountId));
                newBy = (winner != null) ? winner.Name : null;
            }
            Boolean mustWrite = (newDate != a.Last_Contact_Date__c)
                || (newChannel != a.Last_Contact_Channel__c)
                || (newBy != a.Last_Contact_By__c);
            if (mustWrite) {
                toUpdate.add(new Account(
                    Id = accountId,
                    Last_Contact_Date__c = newDate,
                    Last_Contact_Channel__c = newChannel,
                    Last_Contact_By__c = newBy
                ));
            }
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        return toUpdate.size();
    }

    /** Zählregel Task (Design): abgeschlossener Call/E-Mail mit WhatId + ActivityDate. */
    public static Boolean countsTask(Task t) {
        return t != null && t.WhatId != null && t.ActivityDate != null
            && t.Status == 'Completed'
            && (t.Subject == 'Call' || t.Subject == 'Email');
    }

    /**
     * Zählregel Event — Vorbedingung (Design #3): WhatId + ActivityDate gesetzt.
     * Die Ende-Prüfung (EndDateTime <= now || All-Day ab ActivityDate) erfolgt
     * zeilenweise in recompute(), da sie an „jetzt" hängt.
     */
    public static Boolean contributes(Event e) {
        return e != null && e.WhatId != null && e.ActivityDate != null;
    }

    /**
     * Zählregel All-Day-Event (SCRUM-517 ADR-4): EndDateTime = null &&
     * ActivityDate <= evalToday. Reiner Helper — keine Org-Uhr, keine
     * Zeitzone; der Aufrufer reicht das Bewertungsdatum. Deterministisch
     * über alle Grenz-Szenarien unit-getestet (SCRUM504LastContactTest,
     * scrum517_countsAllDay_boundaryMatrix) — Beweis "zu jeder Uhrzeit und
     * an jedem Tag dasselbe korrekte Ergebnis" ohne Org-Uhr-Abhängigkeit.
     */
    public static Boolean countsAllDay(Date activityDate, Date evalToday) {
        return activityDate != null && activityDate <= evalToday;
    }
}
