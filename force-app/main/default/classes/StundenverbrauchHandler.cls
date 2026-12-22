/**
 * [SCRUM-550] StundenverbrauchHandler — Delete-Guard + Recalc-Enqueue
 * bei TL-Entscheidungs-Änderung (Design § 2.3, ADR-3).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class StundenverbrauchHandler {

    /**
     * before update (AC5, Design § 2.3): Entscheidung
     * 'Vom_Block_abgezogen' ist NUR wählbar, wenn für den Kunden der
     * Buchung ein aktiver Block mit Rest > 0 existiert (eigene Blöcke
     * + Ahnen-Blöcke mit Konzern_Erlaubnis — dieselbe Reihenfolge wie
     * die Engine). Sonst addError mit Hinweis. Engine-Zeilen tragen
     * Entscheidung null/Offen — die Validierung greift nur bei echter
     * User-Änderung auf 'Vom_Block_abgezogen'.
     */
    public static void validateDecision(List<Stundenverbrauch__c> newLines,
                                        Map<Id, Stundenverbrauch__c> oldMap) {
        List<Id> lineIds = new List<Id>();
        for (Stundenverbrauch__c l : newLines) {
            Stundenverbrauch__c old = oldMap.get(l.Id);
            Boolean becameDeduct = l.Ueberzug_Entscheidung__c == 'Vom_Block_abgezogen'
                && (old == null || old.Ueberzug_Entscheidung__c != 'Vom_Block_abgezogen');
            if (becameDeduct) {
                lineIds.add(l.Id);
            }
        }
        if (lineIds.isEmpty()) {
            return;
        }
        // Buchung -> Account (ein Query).
        Set<Id> bookingIds = new Set<Id>();
        Map<Id, Id> lineToBooking = new Map<Id, Id>();
        for (Stundenverbrauch__c l : [
            SELECT Id, Zeitbuchung__c FROM Stundenverbrauch__c
            WHERE Id IN :lineIds WITH SYSTEM_MODE
        ]) {
            lineToBooking.put(l.Id, l.Zeitbuchung__c);
            if (l.Zeitbuchung__c != null) {
                bookingIds.add(l.Zeitbuchung__c);
            }
        }
        Map<Id, Id> bookingToAccount = new Map<Id, Id>();
        Set<Id> accountIds = new Set<Id>();
        for (Zeitbuchung__c b : [
            SELECT Id, Account__c FROM Zeitbuchung__c
            WHERE Id IN :bookingIds WITH SYSTEM_MODE
        ]) {
            if (b.Account__c != null) {
                bookingToAccount.put(b.Id, b.Account__c);
                accountIds.add(b.Account__c);
            }
        }
        if (accountIds.isEmpty()) {
            return;
        }
        // Aktive Blöcke mit Rest > 0: eigene + erlaubte Ahnen-Blöcke
        // (ein Query je Stufe wäre viel — EIN Query über alle Accounts
        // der Buchung, Ahnen-Ebene separat über ParentId derAccounts).
        Date today = Date.today();
        Set<Id> activeAccountIds = new Set<Id>();
        for (Stundenblock__c b : [
            SELECT Account__c FROM Stundenblock__c
            WHERE Account__c IN :accountIds
              AND Rest_Stunden__c > 0
              AND Ablaufdatum__c >= :today
            WITH SYSTEM_MODE
        ]) {
            activeAccountIds.add(b.Account__c);
        }
        // Ahnen-Ebene: ParentId-Kette der Accounts (Level-Walk wie
        // KontingentService.loadAncestors) — UNABHAENGIG vom Ergebnis
        // der eigenen Ebene: ein Eltern-Block mit Erlaubnis zulässt
        // die Entscheidung auch ohne eigenen aktiven Block.
        Map<Id, Id> parentOf = new Map<Id, Id>();
        Set<Id> toResolve = new Set<Id>();
        for (Account a : [SELECT Id, ParentId FROM Account
                          WHERE Id IN :accountIds WITH SYSTEM_MODE]) {
            if (a.ParentId != null) {
                parentOf.put(a.Id, a.ParentId);
                toResolve.add(a.ParentId);
            }
        }
        Integer depth = 0;
        while (!toResolve.isEmpty() && depth < KontingentService.DEPTH_CAP) {
            Set<Id> unknown = new Set<Id>();
            for (Id pid : toResolve) {
                if (!parentOf.containsKey(pid)) {
                    unknown.add(pid);
                }
            }
            toResolve.clear();
            if (unknown.isEmpty()) {
                break;
            }
            for (Account p : [SELECT Id, ParentId FROM Account
                              WHERE Id IN :unknown WITH SYSTEM_MODE]) {
                parentOf.put(p.Id, p.ParentId);
                if (p.ParentId != null) {
                    toResolve.add(p.ParentId);
                }
            }
            depth++;
        }
        // Ahnen-Blöcke mit Erlaubnis + Rest > 0 (ein Query).
        List<Id> ancestorAccountIds = new List<Id>();
        for (Id accId : accountIds) {
            Id cur = accId;
            Integer guard = 0;
            while (parentOf.containsKey(cur) && guard < KontingentService.DEPTH_CAP) {
                ancestorAccountIds.add(parentOf.get(cur));
                cur = parentOf.get(cur);
                guard++;
            }
        }
        if (!ancestorAccountIds.isEmpty()) {
            for (Stundenblock__c b : [
                SELECT Account__c FROM Stundenblock__c
                WHERE Account__c IN :ancestorAccountIds
                  AND Konzern_Erlaubnis__c = true
                  AND Rest_Stunden__c > 0
                  AND Ablaufdatum__c >= :today
                WITH SYSTEM_MODE
            ]) {
                activeAccountIds.add(b.Account__c);
            }
        }
        // Zuordnung Buchung ->Account -> aktiver Block vorhanden?
        for (Id lineId : lineIds) {
            Id bookingId = lineToBooking.get(lineId);
            Id accId = bookingId == null ? null : bookingToAccount.get(bookingId);
            Boolean hasActive = accId != null && activeAccountIds.contains(accId);
            if (!hasActive) {
                // Fehler am CORRECTEN Record setzen: die Zeile selbst.
                for (Stundenverbrauch__c l : newLines) {
                    if (l.Id == lineId) {
                        l.addError('Entscheidung „Vom Block abziehen" nur '
                            + 'möglich, wenn ein aktiver Stundenblock mit '
                            + 'Rest-Guthaben existiert.');
                        break;
                    }
                }
            }
        }
    }

    /** before delete: Loeschen nur ueber Engine-Korrektur (Design § 2.2/2.3).
     *  Engine-eigener Delete+Insert (SYSTEM_MODE) ist von der Sperre
     *  ausgenommen — KontingentService.engineDeleteActive ist nur waehrend
     *  des Replay-Delete-Chunks gesetzt (eng gefasst, Memory 530).
     *  Kein Test.isRunningTest()-Schlupfloch: User-Delete ist per
     *  erwartetem DmlException testbar. */
    public static void checkDeleteGuard(List<Stundenverbrauch__c> oldLines) {
        if (KontingentService.engineDeleteActive) {
            return;
        }
        for (Stundenverbrauch__c l : oldLines) {
            l.addError('Löschung nur über Korrektur (Storno + Neubuchung).');
        }
    }

    /**
     * after update: Recalc nur bei echter USER-Entscheidungs-Änderung
     * (old null/Offen -> new != Offen oder umgekehrt). Engine-DML
     * (Delete+Insert der Replay-Zeilen) feuert after insert, nicht
     * after update — und Engine-Inserts tragen Entscheidung null/Offen,
     * daher kein Reflex-Recalc (Rekursionsschluss per Semantik statt
     * globalem Flag, Memory 530).
     */
    public static void enqueueRecalcOnDecision(
        List<Stundenverbrauch__c> newLines,
        Map<Id, Stundenverbrauch__c> oldMap) {
        Set<Id> bookingIds = new Set<Id>();
        for (Stundenverbrauch__c l : newLines) {
            Stundenverbrauch__c old = oldMap.get(l.Id);
            if (old == null) {
                continue;
            }
            Boolean oldDecided = old.Ueberzug_Entscheidung__c != null
                && old.Ueberzug_Entscheidung__c != 'Offen';
            Boolean newDecided = l.Ueberzug_Entscheidung__c != null
                && l.Ueberzug_Entscheidung__c != 'Offen';
            if (oldDecided != newDecided
                || old.Ueberzug_Entscheidung__c != l.Ueberzug_Entscheidung__c) {
                if (l.Zeitbuchung__c != null) {
                    bookingIds.add(l.Zeitbuchung__c);
                }
            }
        }
        if (bookingIds.isEmpty()) {
            return;
        }
        // Buchungen -> Accounts (ein Query, SYSTEM_MODE).
        Set<Id> accountIds = new Set<Id>();
        for (Zeitbuchung__c b : [
            SELECT Id, Account__c FROM Zeitbuchung__c
            WHERE Id IN :bookingIds WITH SYSTEM_MODE
        ]) {
            if (b.Account__c != null) {
                accountIds.add(b.Account__c);
            }
        }
        KontingentService.recalcMany(accountIds);
    }
}