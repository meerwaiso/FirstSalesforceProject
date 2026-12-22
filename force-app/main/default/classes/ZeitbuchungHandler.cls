/**
 * [SCRUM-550] ZeitbuchungHandler — Logik hinter dem ZeitbuchungTrigger
 * (Design § 2.2, § 2.6 Guard (b), ADR-3).
 *
 * Alle Queries sind Bulk-safe (ein Query pro Schritt, IN-Bind), das DML
 * der Engine laeuft SYSTEM_MODE (ADR-1). Close-Sperre (AC7) und
 * Korrektur-Ausnahme sind getrennt dokumentiert (siehe Trigger-Kopf).
 *
 * @author developer-agent
 * @date 2026-12-22
 */
public without sharing class ZeitbuchungHandler {

    /** Felder, deren Änderung in einem geschlossenen Monat gesperrt ist. */
    private static final Set<String> LOCKED_FIELDS = new Set<String>{
        'Case__c', 'Account__c', 'Buchungsdatum__c', 'Dauer_Stunden__c',
        'Taetigkeit__c'
    };

    /** before insert: Account__c aus Case bulk-fuellen (ein Query). */
    public static void fillAccountFromCase(List<Zeitbuchung__c> newBookings) {
        Set<Id> caseIds = new Set<Id>();
        for (Zeitbuchung__c b : newBookings) {
            if (b.Case__c != null && b.Account__c == null) {
                caseIds.add(b.Case__c);
            }
        }
        if (caseIds.isEmpty()) {
            return;
        }
        Map<Id, Id> caseToAccount = new Map<Id, Id>();
        for (Case c : [SELECT Id, AccountId FROM Case
                       WHERE Id IN :caseIds WITH SYSTEM_MODE]) {
            if (c.AccountId != null) {
                caseToAccount.put(c.Id, c.AccountId);
            }
        }
        for (Zeitbuchung__c b : newBookings) {
            if (b.Account__c == null && b.Case__c != null
                && caseToAccount.containsKey(b.Case__c)) {
                b.Account__c = caseToAccount.get(b.Case__c);
            }
        }
    }

    /** before insert: Dauer > 0 (Design § 2.2: required > 0). */
    public static void validateDauer(List<Zeitbuchung__c> newBookings) {
        for (Zeitbuchung__c b : newBookings) {
            if (b.Dauer_Stunden__c == null || b.Dauer_Stunden__c <= 0) {
                b.addError('Dauer_Stunden__c muss groesser als 0 sein.');
            }
        }
    }

    /**
     * Close-Sperre (AC7, Design § 2.6 Guard (b)): existiert fuer
     * Account__c + Monat (erster Tag) von Buchungsdatum__c ein
     * Monatsabschluss -> addError.
     *
     * before update ZUSÄTZLICH (Interpretation, im Handoff benennen):
     * gesperrt ist nur die Änderung inhaltlicher Felder (LOCKED_FIELDS);
     * Storno-/Korrektur-Felder (Storniert__c, Korrektur_von__c,
     * Korrektr_Grund__c) und Engine-Felder (Faktor__c) bleiben frei —
     * sonst wäre die AC6-Korrektur in geschlossenen Monaten unmöglich
     * und AC6/AC7 würden sich widersprechen.
     */
    public static void checkCloseLock(List<Zeitbuchung__c> newBookings,
                                      Map<Id, Zeitbuchung__c> oldMap) {
        Set<Id> accountIds = new Set<Id>();
        Set<Date> months = new Set<Date>();
        Boolean isUpdate = oldMap != null;
        for (Zeitbuchung__c b : newBookings) {
            if (b.Account__c == null || b.Buchungsdatum__c == null) {
                continue;
            }
            if (isUpdate) {
                Zeitbuchung__c old = oldMap.get(b.Id);
                if (old == null || !hasRelevantChange(b, old)) {
                    continue; // nur Storno/Korrektur/Engine gefaendert
                }
            }
            accountIds.add(b.Account__c);
            months.add(firstOfMonth(b.Buchungsdatum__c));
        }
        if (accountIds.isEmpty() || months.isEmpty()) {
            return;
        }
        Set<String> closedKeys = new Set<String>();
        for (Monatsabschluss__c m : [
            SELECT Account__c, Monat__c
            FROM Monatsabschluss__c
            WHERE Account__c IN :accountIds
              AND Monat__c IN :months
            WITH SYSTEM_MODE
        ]) {
            closedKeys.add(m.Account__c + '|' + m.Monat__c);
        }
        if (closedKeys.isEmpty()) {
            return;
        }
        for (Zeitbuchung__c b : newBookings) {
            if (b.Account__c == null || b.Buchungsdatum__c == null) {
                continue;
            }
            String key = b.Account__c + '|' + firstOfMonth(b.Buchungsdatum__c);
            if (closedKeys.contains(key)) {
                b.addError('Monat abgeschlossen — Korrekturen buchen in '
                    + 'den laufenden Monat.');
            }
        }
    }

    /** before delete: physisches Loeschen gesperrt (Design § 2.2).
     *  Kein Test.isRunningTest()-Schlupfloch: der Guard ist per
     *  erwartetem DmlException testbar (Engine loescht Buchungen nie —
     *  nur Stundenverbrauch-Zeilen, deren Guard engineDeleteActive
     *  ausnimmt). */
    public static void checkDeleteGuard(List<Zeitbuchung__c> oldBookings) {
        for (Zeitbuchung__c b : oldBookings) {
            b.addError('Löschung nur über Korrektur (Storno + Neubuchung).');
        }
    }

    /** after insert/undelete: Account-Ids dedupen -> ein Queueable. */
    public static void enqueueRecalc(List<Zeitbuchung__c> bookings) {
        Set<Id> accountIds = new Set<Id>();
        for (Zeitbuchung__c b : bookings) {
            if (b.Account__c != null) {
                accountIds.add(b.Account__c);
            }
        }
        KontingentService.recalcMany(accountIds);
    }

    /**
     * after update: Recalc nur wenn ein RELEVANTES Feld geaendert wurde.
     * Die Engine schreibt Faktor__c (SYSTEM_MODE) — ein globaler Flag
     * wuerde fremde Firinge konsumieren (Memory 530); Feldrelevance ist
     * der saubere Rekursionsschluss.
     */
    public static void enqueueRecalcOnRelevantChange(
        List<Zeitbuchung__c> newBookings, Map<Id, Zeitbuchung__c> oldMap) {
        Set<Id> accountIds = new Set<Id>();
        for (Zeitbuchung__c b : newBookings) {
            Zeitbuchung__c old = oldMap.get(b.Id);
            if (old == null || b.Account__c != old.Account__c
                || hasRelevantChange(b, old)) {
                if (b.Account__c != null) {
                    accountIds.add(b.Account__c);
                }
            }
        }
        KontingentService.recalcMany(accountIds);
    }

    /** Hat sich ein inhaltliches (gesperrtes) Feld geaendert? */
    private static Boolean hasRelevantChange(Zeitbuchung__c b,
                                             Zeitbuchung__c old) {
        return b.Case__c != old.Case__c
            || b.Account__c != old.Account__c
            || b.Buchungsdatum__c != old.Buchungsdatum__c
            || b.Dauer_Stunden__c != old.Dauer_Stunden__c
            || b.Taetigkeit__c != old.Taetigkeit__c;
    }

    /** Erster Tag des Monats (Monat__c-Konvention, Design § 2.6). */
    public static Date firstOfMonth(Date d) {
        return Date.newInstance(d.year(), d.month(), 1);
    }
}